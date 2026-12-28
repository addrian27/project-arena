--!strict
-- Phase 2 match service (server-authoritative, GAME_PLAN §6):
-- owns the live MatchState, advances it on Heartbeat, consumes confirmed
-- kills from KillBus (scoring + killfeed), and replicates state snapshots
-- to every client for the match HUD.
--
-- Phase 3b (step 19): ranked matches are queue-driven. QueueService
-- announces formed proposals on MatchStartBus; this service runs the
-- "local" ones — in place on the hub, or on a claimed match server after
-- the teleport router's arrival grace (BUILD v11). "teleport" proposals
-- belong to the router and are ignored here. Duel and Team Duel get
-- rostered participants only, team-keyed scoring, TeamWipe round rules,
-- forfeit on participant leave (and on roster members who never landed),
-- and Elo deltas through MatchBus. FFA stays the public mid-join mode: it
-- auto-starts a few seconds after the first player arrives (suppressed on
-- a claimed match server) and is abandoned without rewards when a ranked
-- match takes the server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local HttpService = game:GetService("HttpService")

local Contract = require(ReplicatedStorage:WaitForChild("Net"):WaitForChild("Contract"))
local Modes = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Modes"))
local Weapons = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Weapons"))
local MatchState = require(ReplicatedStorage:WaitForChild("Match"):WaitForChild("MatchState"))
local Elo = require(ReplicatedStorage:WaitForChild("Util"):WaitForChild("Elo"))
local KillBus = require(ServerScriptService:WaitForChild("KillBus"))
local MatchBus = require(ServerScriptService:WaitForChild("MatchBus"))
local MatchStartBus = require(ServerScriptService:WaitForChild("MatchStartBus"))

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

-- The mode currently running. FFA is the idle default (mid-join, no lobby);
-- queue proposals swap it to Duel/Team Duel and back.
local activeMode: Modes.ModeId = "FreeForAll"

-- The live ranked match's roster (Phase 3b). Side keys are "teamA"/"teamB"
-- in Team Duel and player keys ("p" .. userId) in Duel, so the kill
-- pipeline and summaries stay uniform across modes.
type RankedRoster = {
	modeId: Modes.ModeId,
	sideByKey: { [number]: string },
	nameById: { [number]: string },
	mmrByUserId: { [number]: number },
}

local rankedRoster: RankedRoster? = nil
-- Proposals that arrived while a match was live or the restart window was
-- deciding what runs next; the next free server starts the head of the line.
local pendingRanked: { MatchStartBus.StartProposal } = {}

local function freshState(modeId: Modes.ModeId): MatchState.MatchState
	return MatchState.new(MatchState.rulesFromMode(Modes.All[modeId]))
end

local currentState: MatchState.MatchState = freshState("FreeForAll")

-- Per-match bookkeeping for the results flow (Phase 3a): a fresh GUID per
-- match (the idempotency key for rewards) and confirmed kills per player.
local currentMatchId: string = HttpService:GenerateGUID()
local matchKills: { [number]: number } = {}

local lobbySince: number? = nil
local restartPending = false
local replicateAccumulator = 0
-- True while a destination server's arrival grace is deciding whether the
-- claimed roster landed; suppresses the FFA auto-start so the ranked match
-- is not beaten to the punch on a match server.
local arrivalWaitActive = false

local function weaponDisplayName(weaponId: string): string
	for _, weapon in ipairs(Weapons.All) do
		if weapon.id == weaponId then
			return weapon.name
		end
	end
	return weaponId
end

-- Side key for a rostered victim, or nil when the victim is not a
-- participant (spectator kill, test dummy, unattributed death).
local function rosterSideFor(userId: number?): string?
	if userId == nil then
		return nil
	end
	local roster = rankedRoster
	if roster == nil then
		return nil
	end
	return roster.sideByKey[userId]
end

-- Side key -> member ratings, the input shape for Elo.resolveSides.
local function rankedSides(roster: RankedRoster): { [string]: { number } }
	local sides: { [string]: { number } } = {}
	for userId, sideKey in pairs(roster.sideByKey) do
		local list = sides[sideKey]
		if list == nil then
			list = {}
			sides[sideKey] = list
		end
		table.insert(list, roster.mmrByUserId[userId])
	end
	return sides
end

-- Forward declarations: scheduleRestart (defined below) hands the restart
-- window's pending proposal to startRankedMatch, and the arrival grace
-- inside startRankedMatch re-enters through acceptProposal; both need
-- applyEvents/the bus handler and are therefore defined after them.
local startRankedMatch: (MatchStartBus.StartProposal) -> ()
local acceptProposal: (MatchStartBus.StartProposal) -> ()

-- Snapshot of the finished match for the economy/results flow (Phase 3a):
-- who was in it, their kills, score, and outcome. FFA rows cover every
-- player present; ranked rows cover the roster only (spectators get no
-- rewards). winnerSide is passed explicitly: the state machine's winner on
-- a normal end, or a forced side on forfeit (nil = draw either way). Score
-- reads points for Continuous modes, round wins otherwise.
local function buildMatchSummary(
	state: MatchState.MatchState,
	matchId: string,
	winnerSide: string?
): MatchBus.MatchSummary
	local rows: { MatchBus.PlayerRow } = {}
	local roster = rankedRoster
	if roster then
		-- Rated modes: one Elo delta per side, shared by its members. A
		-- draw (or a forfeit with nobody standing) pays nobody: deltas come
		-- back empty and mmrDelta stays nil (unrated).
		local deltas = Elo.resolveSides(rankedSides(roster), winnerSide)
		for userId, name in pairs(roster.nameById) do
			local sideKey = roster.sideByKey[userId]
			local won: boolean? = nil
			if winnerSide ~= nil then
				won = winnerSide == sideKey
			end
			table.insert(rows, {
				userId = userId,
				name = name,
				kills = matchKills[userId] or 0,
				score = state.roundWins[sideKey] or 0,
				won = won,
				mmrDelta = deltas[sideKey],
			})
		end
	else
		for _, player in ipairs(Players:GetPlayers()) do
			local sideKey = "p" .. player.UserId
			local score = state.points[sideKey]
			if score == nil then
				score = state.roundWins[sideKey]
			end
			local won: boolean? = nil
			if winnerSide ~= nil then
				won = winnerSide == sideKey
			end
			table.insert(rows, {
				userId = player.UserId,
				name = player.Name,
				kills = matchKills[player.UserId] or 0,
				score = score or 0,
				won = won,
			})
		end
	end
	return { matchId = matchId, mode = activeMode, winner = winnerSide, players = rows }
end

local function replicate()
	matchUpdateRemote:FireAllClients(currentState)
end

-- After MatchEnd (or a forfeit), pause, then start whatever is next: a
-- queued ranked proposal, or a fresh FFA lobby so Studio playtests loop.
local function scheduleRestart()
	if restartPending then
		return
	end
	restartPending = true
	task.delay(RESTART_SECONDS, function()
		restartPending = false
		local nextProposal = table.remove(pendingRanked, 1)
		if nextProposal then
			startRankedMatch(nextProposal)
		else
			activeMode = "FreeForAll"
			currentState = freshState("FreeForAll")
			currentMatchId = HttpService:GenerateGUID()
			matchKills = {}
			lobbySince = nil
			replicate()
		end
	end)
end

-- Events -> side effects: replicate immediately (banner/timer latency) and
-- schedule the next match after MatchEnd.
local function applyEvents(events: { MatchState.MatchEvent })
	if #events == 0 then
		return
	end
	for _, event in ipairs(events) do
		if event.kind == "MatchEnded" then
			-- Phase 3a: hand the finished match to the economy before the
			-- restart is scheduled. The state machine emits MatchEnded exactly
			-- once per match, so this fires once per match.
			MatchBus.publish(buildMatchSummary(currentState, currentMatchId, currentState.winner))
			rankedRoster = nil -- the match is over; the next start decides the mode
			scheduleRestart()
		end
	end
	replicate()
end

-- Kills ---------------------------------------------------------------------

KillBus.onKilled(function(killerUserId: number, victimName: string, weaponId: string, victimUserId: number?)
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
	local roster = rankedRoster
	if roster then
		-- Ranked matches only score eliminations between rostered
		-- participants on opposite sides: spectator kills, test dummies,
		-- unattributable deaths and friendly fire go to the killfeed only.
		local killerSide = roster.sideByKey[killerUserId]
		local victimSide = rosterSideFor(victimUserId)
		if killerSide == nil or victimSide == nil or killerSide == victimSide then
			return
		end
		-- TeamWipe modes tally the victim's side (round deaths); Duel's
		-- FirstElimination ignores the second argument.
		local nextState, events = MatchState.registerElimination(currentState, killerSide, victimSide)
		currentState = nextState
		applyEvents(events)
		return
	end
	local nextState, events = MatchState.registerElimination(currentState, "p" .. killerUserId)
	currentState = nextState
	applyEvents(events)
end)

-- Arrival grace helpers (destination servers, BUILD v11): the teleport
-- router claims the server when the first rostered player lands and
-- republishes the proposal with a window. A side is complete when every
-- roster member is present; the match starts only when both sides are.

local function sideComplete(team: { MatchStartBus.StartRow }): boolean
	for _, row in ipairs(team) do
		if Players:GetPlayerByUserId(row.userId) == nil then
			return false
		end
	end
	return true
end

local function rosterLanded(proposal: MatchStartBus.StartProposal): boolean
	return sideComplete(proposal.teamA) and sideComplete(proposal.teamB)
end

-- A roster member who never landed forfeits their side (shorthanded play is
-- exploitable under death-count rounds — the same stance as the mid-match
-- leaver forfeit below). Both sides incomplete is a draw: nobody stands,
-- nobody is paid. Rows carry zero play, and the Elo deltas come from the
-- same resolveSides path as a normal end, so a teleport forfeit pays exactly
-- like a leaver forfeit.
local function forfeitUnlandedSides(proposal: MatchStartBus.StartProposal)
	local winnerSide: string? = nil
	local aComplete = sideComplete(proposal.teamA)
	local bComplete = sideComplete(proposal.teamB)
	if aComplete and not bComplete then
		winnerSide = "teamA"
	elseif bComplete and not aComplete then
		winnerSide = "teamB"
	end

	local sides: { [string]: { number } } = { teamA = {}, teamB = {} }
	local nameById: { [number]: string } = {}
	local sideByKey: { [number]: string } = {}
	for _, row in ipairs(proposal.teamA) do
		table.insert(sides.teamA, row.mmr)
		nameById[row.userId] = row.name
		sideByKey[row.userId] = "teamA"
	end
	for _, row in ipairs(proposal.teamB) do
		table.insert(sides.teamB, row.mmr)
		nameById[row.userId] = row.name
		sideByKey[row.userId] = "teamB"
	end
	local deltas = Elo.resolveSides(sides, winnerSide)

	local rows: { MatchBus.PlayerRow } = {}
	for userId, name in pairs(nameById) do
		local sideKey = sideByKey[userId]
		local won: boolean? = nil
		if winnerSide ~= nil then
			won = winnerSide == sideKey
		end
		table.insert(rows, {
			userId = userId,
			name = name,
			kills = 0,
			score = 0,
			won = won,
			mmrDelta = deltas[sideKey],
		})
	end

	print(
		("[MatchService] %s match forfeited before start: %s never landed (winner: %s)"):format(
			proposal.modeId,
			if winnerSide == nil then "a side" else tostring(winnerSide),
			tostring(winnerSide)
		)
	)
	MatchBus.publish({
		matchId = HttpService:GenerateGUID(),
		mode = proposal.modeId,
		winner = winnerSide,
		players = rows,
	})
end

-- Queue-driven ranked start ---------------------------------------------------

-- A formed proposal from MatchStartBus becomes a live match on this server.
-- "local" proposals run here (in place on the hub); on a claimed match
-- server the router republishes with an arrival grace, and the match waits
-- for the teleporting roster to land. An FFA match in progress is abandoned
-- without publishing: an interrupted match never paid rewards.
function startRankedMatch(proposal: MatchStartBus.StartProposal)
	if not Modes.isValid(proposal.modeId) or proposal.modeId == "FreeForAll" then
		return -- defensive: FFA is never queued
	end
	if rankedRoster ~= nil then
		-- A ranked match is live: hold the proposal until this server is
		-- free (the restart window starts the head of the line).
		table.insert(pendingRanked, proposal)
		print(("[MatchService] %s match waiting: a ranked match is live"):format(proposal.modeId))
		return
	end
	local grace = proposal.graceSeconds
	if grace ~= nil and grace > 0 then
		-- Destination server (BUILD v11): the router claimed this server and
		-- republished the roster. Wait for the teleport to finish landing
		-- before starting; the FFA auto-start stays suppressed meanwhile.
		arrivalWaitActive = true
		print(("[MatchService] %s match: waiting up to %ds for the roster to land"):format(proposal.modeId, grace))
		task.spawn(function()
			local deadline = os.clock() + grace
			while os.clock() < deadline and not rosterLanded(proposal) do
				task.wait(0.5)
			end
			arrivalWaitActive = false
			if rosterLanded(proposal) then
				-- Re-enter through the acceptance path with the grace
				-- consumed: a live match or an open restart window routes it
				-- fresh (pendingRanked) instead of racing the reset.
				acceptProposal({
					modeId = proposal.modeId,
					teamA = proposal.teamA,
					teamB = proposal.teamB,
					transport = "local",
				})
			else
				forfeitUnlandedSides(proposal)
			end
		end)
		return
	end
	local modeId = proposal.modeId :: Modes.ModeId
	local sideByKey: { [number]: string } = {}
	local nameById: { [number]: string } = {}
	local mmrByUserId: { [number]: number } = {}
	for _, row in ipairs(proposal.teamA) do
		sideByKey[row.userId] = "teamA"
		nameById[row.userId] = row.name
		mmrByUserId[row.userId] = row.mmr
	end
	for _, row in ipairs(proposal.teamB) do
		sideByKey[row.userId] = "teamB"
		nameById[row.userId] = row.name
		mmrByUserId[row.userId] = row.mmr
	end
	rankedRoster = {
		modeId = modeId,
		sideByKey = sideByKey,
		nameById = nameById,
		mmrByUserId = mmrByUserId,
	}
	activeMode = modeId
	currentState = freshState(modeId)
	currentMatchId = HttpService:GenerateGUID()
	matchKills = {}
	lobbySince = nil
	local nextState, events = MatchState.start(currentState)
	currentState = nextState
	print(("[MatchService] %s match started (%d vs %d)"):format(modeId, #proposal.teamA, #proposal.teamB))
	applyEvents(events)
end

-- The acceptance path for MatchStartBus proposals. "teleport" proposals
-- belong to the teleport router (BUILD v11) and are ignored here;
-- everything else runs on this server — in place on the hub, or after the
-- arrival grace on a claimed match server.
function acceptProposal(proposal: MatchStartBus.StartProposal)
	if proposal.transport == "teleport" then
		return
	end
	if restartPending then
		-- The restart window is deciding what runs next; let it pick this
		-- up instead of racing the scheduled reset.
		table.insert(pendingRanked, proposal)
		return
	end
	startRankedMatch(proposal)
end

MatchStartBus.onMatchStart(acceptProposal)

-- A participant leaving a live ranked match forfeits it: the opposing side
-- wins (nobody standing on either side is a draw). Shorthanded play would
-- be exploitable under death-count rounds — a side with fewer players than
-- sideSize can never reach the losing threshold — so a leaver always ends
-- the match instead.
Players.PlayerRemoving:Connect(function(player: Player)
	local roster = rankedRoster
	if roster == nil or roster.sideByKey[player.UserId] == nil then
		return
	end
	local leaverSide = roster.sideByKey[player.UserId]
	local winnerSide: string? = nil
	for userId, sideKey in pairs(roster.sideByKey) do
		if userId ~= player.UserId and sideKey ~= leaverSide and Players:GetPlayerByUserId(userId) ~= nil then
			winnerSide = sideKey
			break
		end
	end
	print(("[MatchService] %s left mid-match; the %s side forfeits"):format(player.Name, tostring(leaverSide)))
	MatchBus.publish(buildMatchSummary(currentState, currentMatchId, winnerSide))
	rankedRoster = nil
	scheduleRestart()
end)

-- Heartbeat loop ------------------------------------------------------------

RunService.Heartbeat:Connect(function(dt: number)
	-- Auto-start: the first player in the server begins the match. Suppressed
	-- while a destination server's arrival grace is deciding (the ranked
	-- match about to start owns the server).
	if currentState.phase == "Lobby" and not arrivalWaitActive then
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
