--!strict
-- Phase 2 match service (server-authoritative, GAME_PLAN §6):
-- owns the live MatchState, advances it on Heartbeat, consumes confirmed
-- kills from KillBus (scoring + killfeed), and replicates state snapshots
-- to every client for the match HUD.
--
-- Phase 2b scope: Free For All only, auto-starting a few seconds after the
-- first player arrives so solo Studio playtests exercise the full loop
-- (countdown -> live -> kills -> match end -> auto-restart). Phase 3a adds
-- the finished-match summary (MatchBus) that feeds rewards and the results
-- screen. Duel and Team Duel need real lobbies/teams; that wiring lands with
-- the Phase 3b queue.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local HttpService = game:GetService("HttpService")

local Contract = require(ReplicatedStorage:WaitForChild("Net"):WaitForChild("Contract"))
local Modes = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Modes"))
local Weapons = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Weapons"))
local MatchState = require(ReplicatedStorage:WaitForChild("Match"):WaitForChild("MatchState"))
local KillBus = require(ServerScriptService:WaitForChild("KillBus"))
local MatchBus = require(ServerScriptService:WaitForChild("MatchBus"))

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

-- Per-match bookkeeping for the results flow (Phase 3a): a fresh GUID per
-- match (the idempotency key for rewards) and confirmed kills per player.
local currentMatchId: string = HttpService:GenerateGUID()
local matchKills: { [number]: number } = {}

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

-- Snapshot of the finished match for the economy/results flow (Phase 3a):
-- every player present, their kills this match, their score, and whether
-- they won. Score reads points for Continuous modes, round wins otherwise.
local function buildMatchSummary(state: MatchState.MatchState, matchId: string): MatchBus.MatchSummary
	local rows: { MatchBus.PlayerRow } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local sideKey = "p" .. player.UserId
		local score = state.points[sideKey]
		if score == nil then
			score = state.roundWins[sideKey]
		end
		local won: boolean? = nil
		if state.winner ~= nil then
			won = state.winner == sideKey
		end
		table.insert(rows, {
			userId = player.UserId,
			name = player.Name,
			kills = matchKills[player.UserId] or 0,
			score = score or 0,
			won = won,
		})
	end
	return { matchId = matchId, mode = ACTIVE_MODE, winner = state.winner, players = rows }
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
		if event.kind == "MatchEnded" then
			-- Phase 3a: hand the finished match to the economy before the
			-- restart is scheduled. The state machine emits MatchEnded exactly
			-- once per match, so this fires once per match.
			MatchBus.publish(buildMatchSummary(currentState, currentMatchId))
			if not restartPending then
				restartPending = true
				task.delay(RESTART_SECONDS, function()
					currentState = freshState()
					currentMatchId = HttpService:GenerateGUID()
					matchKills = {}
					lobbySince = nil
					restartPending = false
					replicate()
				end)
			end
		end
	end
	replicate()
end

-- Kills ---------------------------------------------------------------------

KillBus.onKilled(function(killerUserId: number, victimName: string, weaponId: string)
	if restartPending then
		return
	end
	-- Phase 3a: per-player kill tally for the match summary (rewards).
	matchKills[killerUserId] = (matchKills[killerUserId] or 0) + 1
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
