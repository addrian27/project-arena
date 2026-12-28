--!strict
-- Phase 1 server combat core (authoritative):
-- creates the remotes, validates shot reports, raycasts on the server,
-- applies damage, auto-reloads, respawns, and broadcasts HitConfirmed.
-- Anti-cheat posture (GAME_PLAN §8): the client only reports; every
-- decision (rate, ammo, hit, damage) is made here.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Contract = require(ReplicatedStorage:WaitForChild("Net"):WaitForChild("Contract"))
local Weapons = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Weapons"))
local Damage = require(ReplicatedStorage:WaitForChild("Combat"):WaitForChild("Damage"))
local RateLimiter = require(ReplicatedStorage:WaitForChild("Util"):WaitForChild("RateLimiter"))
local Arena = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Arena"))

-- Server-only kill bus (Phase 2): MatchService consumes these announcements
-- for match scoring and the killfeed.
local KillBus = require(game:GetService("ServerScriptService"):WaitForChild("KillBus"))

-- Rate limit: one token bucket per player. Capacity 4 + 15 shots/s refill
-- covers the fastest weapon (Viper, 900 rpm = 15/s) plus slack; the
-- per-weapon interval check below enforces exact fire rates.
local BUCKET_CAPACITY = 4
local BUCKET_REFILL_PER_SECOND = 15
local RESPAWN_SECONDS = 3
local MAX_HEALTH = 100

-- Remotes -----------------------------------------------------------------

local remotesFolder = Instance.new("Folder")
remotesFolder.Name = "Remotes"

local function makeRemote(name: string): RemoteEvent
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = remotesFolder
	return remote
end

local shotReportRemote = makeRemote(Contract.RemoteEvents.ShotReport)
local hitConfirmedRemote = makeRemote(Contract.RemoteEvents.HitConfirmed)
remotesFolder.Parent = ReplicatedStorage

-- Per-player server state ---------------------------------------------------

type PlayerState = {
	ammo: { [string]: number },
	lastShotAt: { [string]: number },
	reloadingUntil: { [string]: number },
	rateBucket: RateLimiter.Bucket,
}

local states: { [number]: PlayerState } = {}

local function getOrCreateState(player: Player): PlayerState
	local existing = states[player.UserId]
	if existing then
		return existing
	end
	local fresh: PlayerState = {
		ammo = {},
		lastShotAt = {},
		reloadingUntil = {},
		rateBucket = RateLimiter.new(BUCKET_CAPACITY, BUCKET_REFILL_PER_SECOND, os.clock()),
	}
	for _, weapon in ipairs(Weapons.All) do
		fresh.ammo[weapon.id] = weapon.magSize
		fresh.lastShotAt[weapon.id] = 0
		fresh.reloadingUntil[weapon.id] = 0
	end
	states[player.UserId] = fresh
	return fresh
end

-- Characters ----------------------------------------------------------------

local function pickSpawnPosition(): Vector3
	local spawns = Arena.Spawns
	if #spawns == 0 then
		return Vector3.new(0, 5, 0)
	end
	local spawn = spawns[math.random(1, #spawns)]
	return Vector3.new(spawn.x, spawn.y, spawn.z)
end

local function setupCharacter(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.MaxHealth = MAX_HEALTH
	humanoid.Health = MAX_HEALTH

	-- Refill magazines on every spawn.
	local state = getOrCreateState(player)
	for _, weapon in ipairs(Weapons.All) do
		state.ammo[weapon.id] = weapon.magSize
		state.lastShotAt[weapon.id] = 0
		state.reloadingUntil[weapon.id] = 0
	end

	-- Place at a random arena spawn (Phase 1 has no spawn-room logic yet).
	task.defer(function()
		if character.Parent == nil then
			return
		end
		local root = character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			(root :: BasePart).CFrame = CFrame.new(pickSpawnPosition())
		end
	end)

	humanoid.Died:Connect(function()
		task.wait(RESPAWN_SECONDS)
		if player.Parent then
			player:LoadCharacter()
		end
	end)
end

-- Shot handling ---------------------------------------------------------------

local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude

local function handleShot(player: Player, payload: any)
	local character = player.Character
	if not character then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local valid = Contract.validateShotReport(payload)
	if not valid then
		return -- malformed report: drop outright
	end
	local p = payload :: { [string]: any }

	local weapon = Weapons.ByID[p.weaponId]
	if not weapon or not weapon.hitscan then
		return
	end

	local state = getOrCreateState(player)
	local now = os.clock()

	-- Global anti-spam bucket.
	if not RateLimiter.tryConsume(state.rateBucket, now, 1) then
		return
	end

	-- Per-weapon fire-rate interval (exact rpm enforcement).
	local minInterval = 60 / weapon.fireRateRpm
	if now - state.lastShotAt[weapon.id] < minInterval then
		return
	end

	-- Server-side auto-reload when the magazine is empty.
	if now < state.reloadingUntil[weapon.id] then
		return -- still reloading; ignore this trigger pull
	end
	if state.ammo[weapon.id] <= 0 then
		state.ammo[weapon.id] = weapon.magSize
		state.reloadingUntil[weapon.id] = now + weapon.reloadSeconds
		hitConfirmedRemote:FireAllClients({
			shooterId = player.UserId,
			hit = false,
			reloading = true,
			ammoLeft = weapon.magSize,
		})
		return
	end

	state.lastShotAt[weapon.id] = now
	state.ammo[weapon.id] -= 1

	-- Server-authoritative raycast from the reported origin along the
	-- reported direction. Phase 1 trusts the direction (structure, rate, and
	-- ammo are all validated); aim-snap analysis comes with the anti-cheat
	-- pass later.
	local originVec = Vector3.new(p.origin.x, p.origin.y, p.origin.z)
	local directionVec = Vector3.new(p.direction.x, p.direction.y, p.direction.z)
	if directionVec.Magnitude < 0.001 then
		return
	end
	local direction = directionVec.Unit

	raycastParams.FilterDescendantsInstances = { character }
	local result = Workspace:Raycast(originVec, direction * weapon.rangeStuds, raycastParams)

	local endpoint: Vector3
	local hitPlayer: Player? = nil
	local hitTarget = false -- true for players and tagged test dummies
	local zone: Damage.HitZone? = nil
	local damage = 0
	local killed = false

	if result then
		endpoint = result.Position
		local hitPart = result.Instance
		local targetCharacter = hitPart:FindFirstAncestorWhichIsA("Model")
		-- Direct child first (standard rigs), then a recursive fallback for
		-- rigs that nest the Humanoid deeper (playtest round 5 bug).
		local targetHumanoid = targetCharacter
			and (
				targetCharacter:FindFirstChildOfClass("Humanoid")
				or targetCharacter:FindFirstChildWhichIsA("Humanoid", true)
			)
		if targetCharacter and targetHumanoid and targetHumanoid.Health > 0 then
			local targetPlayer = Players:GetPlayerFromCharacter(targetCharacter)
			-- Phase 1 feel-test targets: rigs tagged TestDummy by
			-- TestDummies.server. Same damage path as players; they get no
			-- victimId (they are not players).
			local isTestDummy = targetCharacter:GetAttribute("TestDummy") == true
			if targetPlayer or isTestDummy then
				if targetPlayer then
					hitPlayer = targetPlayer
				end
				hitTarget = true
				local zoneNow = Damage.zoneForPartName(hitPart.Name)
				zone = zoneNow
				local distance = (result.Position - originVec).Magnitude
				damage = Damage.compute(weapon, zoneNow, distance)
				targetHumanoid:TakeDamage(damage, player)
				killed = targetHumanoid.Health <= 0
				if killed then
					-- Phase 2: announce the elimination for match scoring + killfeed.
					-- victimUserId (nil for test dummies) lets MatchService map the
					-- victim onto a ranked side; the character name cannot do that
					-- reliably.
					KillBus.publish(
						player.UserId,
						targetCharacter.Name,
						weapon.id,
						if hitPlayer then hitPlayer.UserId else nil
					)
				end
			end
		end
	else
		endpoint = originVec + direction * weapon.rangeStuds
	end

	-- Broadcast to everyone: the shooter gets feedback/FX; others will show
	-- tracers + a kill feed in Phase 2.
	hitConfirmedRemote:FireAllClients({
		shooterId = player.UserId,
		victimId = if hitPlayer then hitPlayer.UserId else nil,
		hit = hitTarget,
		zone = zone,
		damage = damage,
		kill = killed,
		reloading = false,
		ammoLeft = state.ammo[weapon.id],
		endpoint = { x = endpoint.X, y = endpoint.Y, z = endpoint.Z },
	})
end

-- Wiring ----------------------------------------------------------------------

Players.PlayerAdded:Connect(function(player: Player)
	getOrCreateState(player)
	player.CharacterAdded:Connect(function(character: Model)
		setupCharacter(player, character)
	end)
	if player.Character then
		setupCharacter(player, player.Character)
	end
end)

Players.PlayerRemoving:Connect(function(player: Player)
	states[player.UserId] = nil
end)

-- Players already in-game when this script starts (edge case; normally none).
for _, player in ipairs(Players:GetPlayers()) do
	getOrCreateState(player)
	player.CharacterAdded:Connect(function(character: Model)
		setupCharacter(player, character)
	end)
end

shotReportRemote.OnServerEvent:Connect(function(player: Player, payload: any)
	local ok, err = pcall(handleShot, player, payload)
	if not ok then
		-- Never let a bad payload kill the service; log for review.
		warn("[CombatService] shot handler error: " .. tostring(err))
	end
end)
