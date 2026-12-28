--!strict
-- Phase 3b (step 19): live matchmaking queues for the ranked modes.
--
-- Players join a queue through the QueueJoin remote, validated against their
-- live profile via SessionRegistry (eligibility + MMR). Every second the
-- pairing tick runs QueueCore.formMatch over each queue; a formed match is
-- announced on QueuedForMatch, its players leave the queue, and the roster
-- is published on MatchStartBus. The proposal carries the transport intent:
-- with a hub place configured (Config/Places) the teleport router moves the
-- roster to a reserved match server; without one, MatchService runs it in
-- place.
--
-- FFA is deliberately never queued: it is the public mid-join mode (step 20).
-- Cross-server queues via MemoryStore land with the hub phase too; one
-- server's in-memory queue is the honest v1 (and all Studio can test).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Contract = require(ReplicatedStorage:WaitForChild("Net"):WaitForChild("Contract"))
local Modes = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Modes"))
local Places = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Places"))
local QueueCore = require(ReplicatedStorage:WaitForChild("Queue"):WaitForChild("QueueCore"))
local MatchStartBus = require(ServerScriptService:WaitForChild("MatchStartBus"))
local SessionRegistry = require(ServerScriptService:WaitForChild("SessionRegistry"))

local TICK_SECONDS = 1

-- modeId -> userId -> entry. A player may sit in at most one queue at a time.
local queues: { [string]: { [number]: QueueCore.QueueEntry } } = {
	Duel = {},
	TeamDuel = {},
}

-- Ranked modes split their roster evenly (Duel 1v1, Team Duel 5v5); FFA has
-- no teams and is never queued. Returns nil for anything unqueueable.
local function teamSizeFor(modeId: string): number?
	if not Modes.isValid(modeId) or modeId == "FreeForAll" then
		return nil
	end
	local rules = Modes.All[modeId :: Modes.ModeId]
	return math.floor(rules.maxPlayers / 2)
end

local function countEntries(queue: { [number]: QueueCore.QueueEntry }): number
	local count = 0
	for _ in pairs(queue) do
		count += 1
	end
	return count
end

-- Removes the player from whichever queue they are in; returns that mode.
local function leaveQueue(userId: number): string?
	for modeId, queue in pairs(queues) do
		if queue[userId] then
			queue[userId] = nil
			return modeId
		end
	end
	return nil
end

-- Remotes: one folder per service (same pattern as MatchRemotes).
local remotesFolder = Instance.new("Folder")
remotesFolder.Name = "QueueRemotes"

local function makeRemote(name: string): RemoteEvent
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = remotesFolder
	return remote
end

local queueJoinRemote = makeRemote(Contract.RemoteEvents.QueueJoin)
local queueLeaveRemote = makeRemote(Contract.RemoteEvents.QueueLeave)
local queueUpdateRemote = makeRemote(Contract.RemoteEvents.QueueUpdate)
local queuedForMatchRemote = makeRemote(Contract.RemoteEvents.QueuedForMatch)

remotesFolder.Parent = ReplicatedStorage

type StatusPayload = {
	queued: boolean,
	mode: string?,
	waitSeconds: number,
	queueSize: number,
	error: string?,
}

local function sendStatus(
	userId: number,
	queued: boolean,
	modeId: string?,
	waitSeconds: number,
	queueSize: number,
	errorMessage: string?
)
	local player = Players:GetPlayerByUserId(userId)
	if player then
		local payload: StatusPayload = {
			queued = queued,
			mode = modeId,
			waitSeconds = waitSeconds,
			queueSize = queueSize,
			error = errorMessage,
		}
		queueUpdateRemote:FireClient(player, payload)
	end
end

queueJoinRemote.OnServerEvent:Connect(function(player: Player, modeId: any)
	if type(modeId) ~= "string" then
		return
	end
	local userId = player.UserId

	if modeId == "FreeForAll" then
		sendStatus(userId, false, nil, 0, 0, "Free For All is join-in-place, not queued")
		return
	end
	if not Modes.isValid(modeId) then
		sendStatus(userId, false, nil, 0, 0, "unknown mode")
		return
	end

	-- Already queued? Re-send the current status instead of double-joining.
	for queuedMode, queue in pairs(queues) do
		local entry = queue[userId]
		if entry then
			sendStatus(userId, true, queuedMode, os.time() - entry.joinedAt, countEntries(queue), nil)
			return
		end
	end

	local session = SessionRegistry.get(userId)
	if session == nil then
		sendStatus(userId, false, nil, 0, 0, "profile still loading, try again")
		return
	end
	local profile = session.profile

	local eligible, reason = QueueCore.isEligible(profile.bans.strikes, profile.level)
	if not eligible then
		sendStatus(userId, false, nil, 0, 0, reason or "ineligible")
		return
	end

	-- No party system yet: everyone joins solo (party size 1 always fits).
	local partyFits, partyReason = QueueCore.partyFitsTeam(1, teamSizeFor(modeId) or 1)
	if not partyFits then
		sendStatus(userId, false, nil, 0, 0, partyReason or "party too large")
		return
	end

	queues[modeId][userId] = {
		userId = userId,
		name = player.Name,
		mmr = profile.rank.mmr,
		partyId = nil,
		joinedAt = os.time(),
	}
	sendStatus(userId, true, modeId, 0, countEntries(queues[modeId]), nil)
	print(("[QueueService] %s queued for %s (MMR %d)"):format(player.Name, modeId, profile.rank.mmr))
end)

queueLeaveRemote.OnServerEvent:Connect(function(player: Player)
	if leaveQueue(player.UserId) then
		sendStatus(player.UserId, false, nil, 0, 0, nil)
	end
end)

Players.PlayerRemoving:Connect(function(player: Player)
	leaveQueue(player.UserId)
end)

type TeamRow = { userId: number, name: string, mmr: number }

local function teamRows(team: QueueCore.Team): { TeamRow }
	local rows: { TeamRow } = {}
	for _, entry in ipairs(team.entries) do
		table.insert(rows, { userId = entry.userId, name = entry.name, mmr = entry.mmr })
	end
	return rows
end

local function teamSummary(team: QueueCore.Team): string
	local names: { string } = {}
	for _, entry in ipairs(team.entries) do
		table.insert(names, entry.name)
	end
	return table.concat(names, ", ") .. " (" .. tostring(team.mmr) .. ")"
end

local function announceMatch(modeId: string, proposal: QueueCore.MatchProposal)
	local queue = queues[modeId]
	for _, team in ipairs({ proposal.teamA, proposal.teamB }) do
		for _, entry in ipairs(team.entries) do
			queue[entry.userId] = nil
		end
	end

	print(
		("[QueueService] %s match formed: %s vs %s"):format(
			modeId,
			teamSummary(proposal.teamA),
			teamSummary(proposal.teamB)
		)
	)

	-- The roster rows double as the MatchStartBus payload. transport decides
	-- who runs the match: a configured hub means the teleport router moves
	-- the roster to a reserved match server; otherwise MatchService runs it
	-- in place (the pre-router behavior).
	local rowsA = teamRows(proposal.teamA)
	local rowsB = teamRows(proposal.teamB)
	MatchStartBus.publish({
		modeId = modeId,
		teamA = rowsA,
		teamB = rowsB,
		transport = if Places.hub ~= nil then "teleport" else "local",
	})

	local payload = {
		mode = modeId,
		teams = {
			teamA = rowsA,
			teamB = rowsB,
		},
	}
	for _, team in ipairs({ proposal.teamA, proposal.teamB }) do
		for _, entry in ipairs(team.entries) do
			local foundPlayer = Players:GetPlayerByUserId(entry.userId)
			if foundPlayer then
				queuedForMatchRemote:FireClient(foundPlayer, payload)
				sendStatus(entry.userId, false, nil, 0, 0, nil)
			end
		end
	end
end

-- Pairing tick: refresh wait times, then pair as many matches as each queue
-- allows. Every accepted proposal removes at least two players, so the inner
-- loop always terminates.
task.spawn(function()
	while true do
		task.wait(TICK_SECONDS)
		local now = os.time()
		for modeId, queue in pairs(queues) do
			for userId, entry in pairs(queue) do
				local player = Players:GetPlayerByUserId(userId)
				if player then
					sendStatus(userId, true, modeId, now - entry.joinedAt, countEntries(queue), nil)
				else
					queue[userId] = nil -- ghost (left without PlayerRemoving)
				end
			end

			local teamSize = teamSizeFor(modeId)
			if teamSize then
				while true do
					local entries: { QueueCore.QueueEntry } = {}
					for _, entry in pairs(queue) do
						table.insert(entries, entry)
					end
					local proposal = QueueCore.formMatch(entries, now, teamSize)
					if proposal == nil then
						break
					end
					announceMatch(modeId, proposal)
				end
			end
		end
	end
end)
