--!strict
-- Phase 3b teleport router (step 7, GAME_PLAN §6): moves formed ranked
-- rosters from the hub server onto a reserved match server, and claims the
-- destination. BUILD v11.
--
-- Hub side: subscribes MatchStartBus. A "teleport" proposal generates a
-- reserved-server ID (HttpService:GenerateGUID(false) — the current API;
-- TeleportService:ReserveServer and access codes are deprecated), attaches
-- the roster as teleport data, and calls TeleportAsync. Reserved servers
-- are created on demand: the first teleport with a new reserved ID creates
-- the match server (Creator Hub: "Teleport to private servers"). On failure
-- it republishes the proposal as "local" so a teleport outage degrades to
-- in-place matches instead of stranding the roster — this is also what
-- makes Studio testing work, since Studio cannot teleport between servers.
--
-- Destination side: the first arriving player whose join data carries a
-- valid payload claims the server (once) and republishes the roster locally
-- with an arrival grace window; MatchService starts the match once the
-- roster has landed, or forfeits the sides that never showed when the
-- window expires.
--
-- Handoff: teleported players are marked in TeleportHandoff so the hub
-- skips its leave-save; the destination loads each profile and becomes its
-- sole writer, so the match-end save (Elo/rewards) cannot be lock-aborted
-- by the hub's fresh stamp.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")

local Places = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Places"))
local TeleportPayload = require(ReplicatedStorage:WaitForChild("Match"):WaitForChild("TeleportPayload"))
local MatchStartBus = require(ServerScriptService:WaitForChild("MatchStartBus"))
local TeleportHandoff = require(ServerScriptService:WaitForChild("TeleportHandoff"))

-- Seconds the destination waits for the roster to land after the first
-- arrival before MatchService starts (all present) or forfeits the missing
-- sides (expired). Long enough for a 10-player teleport to finish loading.
local ARRIVAL_GRACE_SECONDS = 20

-- TeleportData rides as a JSON string (the classic, size-capped form); the
-- destination also accepts a decoded table in case engine semantics change.
local TELEPORT_DATA_MAX_BYTES = 6000

-- Destination side: one claim per server, ever.
local claimed = false

-- Hub side ------------------------------------------------------------------

-- The roster's Player instances, in proposal order. A player who left after
-- the proposal formed is skipped here; the destination's arrival grace
-- forfeits their side if they never show (shorthanded starts are rejected).
local function collectRosterPlayers(teamA: { MatchStartBus.StartRow }, teamB: { MatchStartBus.StartRow }): { Player }
	local players: { Player } = {}
	for _, team in ipairs({ teamA, teamB }) do
		for _, row in ipairs(team) do
			local player = Players:GetPlayerByUserId(row.userId)
			if player then
				table.insert(players, player)
			end
		end
	end
	return players
end

-- True when the roster is on its way to a reserved match server. Returns
-- false (caller falls back to an in-place start) when teleporting is
-- impossible or fails.
local function teleportRoster(proposal: MatchStartBus.StartProposal): boolean
	local hubPlaceId = Places.hub
	if hubPlaceId == nil then
		return false -- no hub configured: nowhere to teleport to
	end

	local players = collectRosterPlayers(proposal.teamA, proposal.teamB)
	if #players == 0 then
		return false -- the whole roster left before the teleport
	end

	local payload = TeleportPayload.build(proposal.modeId, proposal.teamA, proposal.teamB)
	local encoded = HttpService:JSONEncode(payload)
	if #encoded > TELEPORT_DATA_MAX_BYTES then
		warn(("[TeleportRouter] payload too large (%d bytes); running the match in place"):format(#encoded))
		return false
	end

	-- Current reserved-server flow: a fresh GUID per match. The first
	-- TeleportAsync with this ID creates the match server on demand.
	local reservedServerId = HttpService:GenerateGUID(false)
	local teleportOptions = Instance.new("TeleportOptions")
	teleportOptions.ReservedServerId = reservedServerId
	teleportOptions:SetTeleportData(encoded)

	local ok, err = pcall(function()
		TeleportService:TeleportAsync(hubPlaceId, players, teleportOptions)
	end)
	if not ok then
		warn(("[TeleportRouter] TeleportAsync failed: %s"):format(tostring(err)))
		return false
	end

	-- Mark the departures so the hub skips its leave-saves for this roster
	-- (see TeleportHandoff); the destination owns the profiles from here.
	for _, row in ipairs(proposal.teamA) do
		TeleportHandoff.mark(row.userId)
	end
	for _, row in ipairs(proposal.teamB) do
		TeleportHandoff.mark(row.userId)
	end

	print(
		("[TeleportRouter] %s match -> reserved server %s (%d player(s) teleported)"):format(
			proposal.modeId,
			reservedServerId,
			#players
		)
	)
	return true
end

MatchStartBus.onMatchStart(function(proposal: MatchStartBus.StartProposal)
	if proposal.transport ~= "teleport" then
		return -- in-place proposals belong to MatchService
	end
	if teleportRoster(proposal) then
		return
	end
	-- Teleport unavailable or failed: run it here rather than strand a
	-- formed match (Studio always lands on this path).
	print("[TeleportRouter] falling back to an in-place match")
	MatchStartBus.publish({
		modeId = proposal.modeId,
		teamA = proposal.teamA,
		teamB = proposal.teamB,
		transport = "local",
	})
end)

-- Destination side ----------------------------------------------------------

-- Reads one arriving player's join data; claims the server on the first
-- valid payload and republishes the roster for MatchService with the
-- arrival grace window. Join data is server-trusted (the client-visible
-- copy is spoofable and never read here).
local function claimMatchServer(player: Player)
	if claimed then
		return
	end
	local joinData = player:GetJoinData()
	local raw: any = if joinData ~= nil then joinData.TeleportData else nil
	if raw == nil then
		return -- an ordinary join: no router payload
	end
	if type(raw) == "string" then
		local decodeOk, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if not decodeOk then
			warn(("[TeleportRouter] teleport data from %s is not valid JSON"):format(player.Name))
			return
		end
		raw = decoded
	end
	local payload, reason = TeleportPayload.validate(raw)
	if payload == nil then
		warn(("[TeleportRouter] invalid teleport payload from %s (%s)"):format(player.Name, tostring(reason)))
		return
	end

	claimed = true
	print(
		("[TeleportRouter] match server claimed: %s (%d vs %d), waiting for the roster to land"):format(
			payload.modeId,
			#payload.teamA,
			#payload.teamB
		)
	)
	MatchStartBus.publish({
		modeId = payload.modeId,
		teamA = payload.teamA,
		teamB = payload.teamB,
		transport = "local",
		graceSeconds = ARRIVAL_GRACE_SECONDS,
	})
end

Players.PlayerAdded:Connect(claimMatchServer)
-- A reserved server normally boots empty; this covers players already
-- present if the script ever starts late.
for _, player in ipairs(Players:GetPlayers()) do
	claimMatchServer(player)
end
