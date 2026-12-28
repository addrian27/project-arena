--!strict
-- Phase 2 match service (server-authoritative, GAME_PLAN §6):
-- owns the live MatchState, advances it on Heartbeat, consumes confirmed
-- kills from KillBus (scoring + killfeed), and replicates state snapshots
-- to every client for the match HUD.
--
-- Phase 2b scope: Free For All only, auto-starting a few seconds after the
-- first player arrives so solo Studio playtests exercise the full loop
-- (countdown -> live -> kills -> match end -> auto-restart). Duel and Team
-- Duel need real lobbies/teams; that wiring lands with Phase 2c.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Contract = require(ReplicatedStorage:WaitForChild("Net"):WaitForChild("Contract"))
local Modes = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Modes"))
local Weapons = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Weapons"))
local MatchState = require(ReplicatedStorage:WaitForChild("Match"):WaitForChild("MatchState"))
local KillBus = require(ServerScriptService:WaitForChild("KillBus"))

-- Phase 2b placeholder mode: FFA works solo (test dummies are valid targets)
-- and needs no lobby. Mode selection UI replaces this constant in Phase 3+.
local ACTIVE_MODE: Modes.ModeId = "FreeForAll"

local AUTO_START_SECONDS = 5 -- solo Studio: match starts shortly after first join
local RESTART_SECONDS = 6 -- pause after MatchEnd before a fresh match
local REPLICATE_EVERY = 0.25 -- state snapshot cadence (HUD timer is 4 Hz)

-- Remotes ------------------------------------------------------------------
-- CombatService owns the "Remotes" folder; to stay decoupled and
-- load-order-safe, the match remotes live in their own folder.

local remotesFolder = Instance.new("Folder")
remotesFolder.Name = "MatchRemotes"

local function makeRemote(name: string): RemoteEvent
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = remotesFolder
	return remote
end

local matchUpdateRemote = makeRemote(Contract.RemoteEvents.MatchUpdate)
local killFeedRemote = makeRemote(Contract.RemoteEvents.KillFeed)
remotesFolder.Parent = ReplicatedStorage

-- Match state ---------------------------------------------------------------

local modeRules = Modes.All[ACTIVE_MODE]

local function freshState(): MatchState.MatchState
	return MatchState.new(MatchState.rulesFromMode(modeRules))
end

local currentState: MatchState.MatchState = freshState()

local lobbySince: number? = nil
local restartPending = false
local replicateAccumulator = 0

local function weaponDisplayName(weaponId: string): string
	for _, weapon in ipairs(Weapons.All) do
		if weapon.id == weaponId then
			return weapon.name
		end
	end
	return weaponId
end

local function replicate()
	matchUpdateRemote:FireAllClients(currentState)
end

-- Events -> side effects: replicate immediately (banner/timer latency) and
-- schedule a fresh match after MatchEnd so Studio playtests loop forever.
local function applyEvents(events: { MatchState.MatchEvent })
	if #events == 0 then
		return
	end
	for _, event in ipairs(events) do
		if event.kind == "MatchEnded" and not restartPending then
			restartPending = true
			task.delay(RESTART_SECONDS, function()
				currentState = freshState()
				lobbySince = nil
				restartPending = false
				replicate()
			end)
		end
	end
	replicate()
end

-- Kills ---------------------------------------------------------------------

KillBus.onKilled(function(killerUserId: number, victimName: string, weaponId: string)
	if restartPending then
		return
	end
	local killer = Players:GetPlayerByUserId(killerUserId)
	if not killer then
		return -- already left; the kill counts for nobody
	end
	killFeedRemote:FireAllClients({
		killer = killer.Name,
		victim = victimName,
		weapon = weaponDisplayName(weaponId),
	})
	-- Scoring ignores eliminations outside RoundActive (MatchState guards).
	local nextState, events = MatchState.registerElimination(currentState, "p" .. killerUserId)
	currentState = nextState
	applyEvents(events)
end)

-- Heartbeat loop ------------------------------------------------------------

RunService.Heartbeat:Connect(function(dt: number)
	-- Auto-start: the first player in the server begins the match.
	if currentState.phase == "Lobby" then
		if #Players:GetPlayers() > 0 then
			if lobbySince == nil then
				lobbySince = os.clock()
			elseif os.clock() - lobbySince >= AUTO_START_SECONDS then
				local nextState, events = MatchState.start(currentState)
				currentState = nextState
				applyEvents(events)
			end
		else
			lobbySince = nil
		end
	end

	local nextState, events = MatchState.advance(currentState, dt)
	currentState = nextState
	applyEvents(events)

	replicateAccumulator += dt
	if replicateAccumulator >= REPLICATE_EVERY then
		replicateAccumulator = 0
		replicate()
	end
end)
