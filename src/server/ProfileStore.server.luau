--!strict
-- Phase 2c persistence (GAME_PLAN §5.1): loads and saves player profiles
-- through DataStore and surfaces match stats as leaderstats.
--
-- Pattern: GetAsync on join (pcall + retry), UpdateAsync on leave and on
-- BindToClose, with a lock-key stamp so two servers never clobber each
-- other's writes. A full session-lock library (ProfileService-style
-- heartbeats) lands with the hub/teleport phase in Phase 3.
--
-- Phase 3a: finished matches arrive via MatchBus; rewards (keys/XP/level,
-- idempotently per match UUID via Util/Grants) are applied here and the
-- results packet is broadcast on the MatchResults remote.
--
-- Phase 3b: the teleport router marks players it moves to a match server
-- (TeleportHandoff); their leave-save is skipped here so the destination
-- server becomes the profile's sole writer — otherwise this server's fresh
-- lock would abort the destination's match-end save (Elo/rewards).
--
-- Studio note: with "Enable Studio Access to API Services" off, DataStore
-- calls error. This service degrades to in-memory-only profiles and warns
-- once instead of spamming the output.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local DataStoreService = game:GetService("DataStoreService")

local Profile = require(ReplicatedStorage:WaitForChild("Save"):WaitForChild("Profile"))
local Rewards = require(ReplicatedStorage:WaitForChild("Save"):WaitForChild("Rewards"))
local Ranks = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Ranks"))
local Contract = require(ReplicatedStorage:WaitForChild("Net"):WaitForChild("Contract"))
local KillBus = require(ServerScriptService:WaitForChild("KillBus"))
local MatchBus = require(ServerScriptService:WaitForChild("MatchBus"))
local SessionRegistry = require(ServerScriptService:WaitForChild("SessionRegistry"))
local TeleportHandoff = require(ServerScriptService:WaitForChild("TeleportHandoff"))

local DATASTORE_NAME = "PlayerProfiles_v1"
local LOCK_FIELD = "_lock"
local LOCK_STALE_SECONDS = 300
local LOAD_ATTEMPTS = 3
local SAVE_ATTEMPTS = 3
local RETRY_DELAY_SECONDS = 2
local SERVER_ID = game.JobId

local dataStoreAvailable = true
local warnedUnavailable = false

type StatWidgets = {
	wins: IntValue,
	keys: IntValue,
	losses: IntValue,
	kills: IntValue,
	deaths: IntValue,
	rank: StringValue,
}

type Session = {
	profile: Profile.Profile,
	widgets: StatWidgets,
}

local sessions: { [number]: Session } = {}

local function markUnavailable(reason: string)
	dataStoreAvailable = false
	if not warnedUnavailable then
		warnedUnavailable = true
		warn(
			"[ProfileStore] DataStore unavailable ("
				.. reason
				.. ") - profiles are in-memory only for this session. Enable Studio Access to API Services (Game Settings > Security) to test persistence."
		)
	end
end

local dataStore: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(DATASTORE_NAME)
	end)
	if ok then
		dataStore = result :: DataStore
	else
		markUnavailable(tostring(result))
	end
end

local function keyFor(userId: number): string
	return "Profile_" .. userId
end

-- A fresh lock held by another server means that server owns the profile;
-- writing would clobber it. Stale locks (e.g. from a crashed server) are
-- ignored so saves are never blocked forever.
local function isLockedByOtherServer(old: any): boolean
	if type(old) ~= "table" then
		return false
	end
	local lock = (old :: { [string]: any })[LOCK_FIELD]
	if type(lock) ~= "table" then
		return false
	end
	local lockData = lock :: { [string]: any }
	local serverId = lockData.serverId
	local lockedAt = lockData.time
	if type(serverId) ~= "string" or type(lockedAt) ~= "number" then
		return false
	end
	return serverId ~= SERVER_ID and (os.time() - lockedAt) < LOCK_STALE_SECONDS
end

local function loadProfile(player: Player): Profile.Profile
	local store = dataStore
	if dataStoreAvailable and store then
		local result: any = nil
		local ok, err = pcall(function()
			result = store:GetAsync(keyFor(player.UserId))
		end)
		if not ok then
			markUnavailable(tostring(err))
		elseif type(result) == "table" then
			local profile, validationError = Profile.validate(result)
			if profile then
				return profile
			end
			warn(
				("[ProfileStore] stored profile for %d failed validation (%s); starting fresh"):format(
					player.UserId,
					tostring(validationError)
				)
			)
		end
	end
	return Profile.new()
end

-- UpdateAsync with retry; the lock stamp goes on every write. Returns true
-- when the write landed; a foreign-lock skip or exhausted retries return
-- false. BindToClose passes attempts = 1 to stay inside the ~30s budget.
local function saveProfile(userId: number, profile: Profile.Profile, attempts: number?): boolean
	local store = dataStore
	if not (dataStoreAvailable and store) then
		return false
	end
	local maxAttempts = attempts or SAVE_ATTEMPTS
	for attempt = 1, maxAttempts do
		local lockAborted = false
		local ok, err = pcall(function()
			store:UpdateAsync(keyFor(userId), function(old: any)
				if isLockedByOtherServer(old) then
					lockAborted = true
					return nil
				end
				local stamped = profile :: any
				stamped[LOCK_FIELD] = { serverId = SERVER_ID, time = os.time() }
				return stamped
			end)
		end)
		if ok and not lockAborted then
			return true
		end
		if lockAborted then
			warn(("[ProfileStore] save for %d skipped: another server holds the profile lock"):format(userId))
			return false
		end
		warn(
			("[ProfileStore] save attempt %d/%d failed for %d: %s"):format(attempt, maxAttempts, userId, tostring(err))
		)
		if attempt < maxAttempts then
			task.wait(RETRY_DELAY_SECONDS)
		end
	end
	markUnavailable("repeated save failures")
	return false
end

local function setupLeaderstats(player: Player, profile: Profile.Profile): StatWidgets
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"

	local function intStat(name: string, value: number): IntValue
		local stat = Instance.new("IntValue")
		stat.Name = name
		stat.Value = value
		stat.Parent = leaderstats
		return stat
	end

	-- Wins sorts first: the leaderboard orders by the first numeric value.
	local widgets: StatWidgets = {
		wins = intStat("Wins", profile.stats.wins),
		keys = intStat("Keys", profile.keys),
		losses = intStat("Losses", profile.stats.losses),
		kills = intStat("Kills", profile.stats.kills),
		deaths = intStat("Deaths", profile.stats.deaths),
		rank = Instance.new("StringValue"),
	}

	widgets.rank.Name = "Rank"
	widgets.rank.Value = Ranks.tierForMMR(profile.rank.mmr)
	widgets.rank.Parent = leaderstats

	leaderstats.Parent = player
	return widgets
end

local function syncLeaderstats(session: Session)
	local stats = session.profile.stats
	local widgets = session.widgets
	widgets.wins.Value = stats.wins
	widgets.keys.Value = session.profile.keys
	widgets.losses.Value = stats.losses
	widgets.kills.Value = stats.kills
	widgets.deaths.Value = stats.deaths
	widgets.rank.Value = Ranks.tierForMMR(session.profile.rank.mmr)
end

local function onPlayerAdded(player: Player)
	local profile = loadProfile(player)
	local widgets = setupLeaderstats(player, profile)
	sessions[player.UserId] = { profile = profile, widgets = widgets }
	SessionRegistry.register(player.UserId, player.Name, profile)

	-- Deaths count every cause (combat or environmental) via Died; kills come
	-- from the KillBus below. CombatService owns respawn, independently.
	player.CharacterAdded:Connect(function(character: Model)
		local humanoid = character:WaitForChild("Humanoid") :: Humanoid
		humanoid.Died:Connect(function()
			local session = sessions[player.UserId]
			if session then
				Profile.addDeath(session.profile)
				syncLeaderstats(session)
			end
		end)
	end)
end

-- Match results (Phase 3a) ---------------------------------------------------
-- ProfileStore owns its own remote folder (same one-folder-per-service
-- pattern as MatchRemotes): the results packet carries the scoreboard plus
-- each player's idempotent rewards, so the client renders everything from a
-- single payload.

local resultsFolder = Instance.new("Folder")
resultsFolder.Name = "ResultsRemotes"

local matchResultsRemote = Instance.new("RemoteEvent")
matchResultsRemote.Name = Contract.RemoteEvents.MatchResults
matchResultsRemote.Parent = resultsFolder

resultsFolder.Parent = ReplicatedStorage

MatchBus.onMatchEnded(function(summary: MatchBus.MatchSummary)
	local todayDate = os.date("!%Y-%m-%d") -- UTC day boundary, identical on every server
	local rows = {}
	for _, row in ipairs(summary.players) do
		local session = sessions[row.userId]
		local rewards = nil
		if session then
			-- Rated modes (Duel/Team Duel) carry Elo deltas from
			-- MatchService; FFA and draws stay nil (unrated).
			rewards = Rewards.applyMatch(
				session.profile,
				{ won = row.won, kills = row.kills, mmrDelta = row.mmrDelta },
				summary.matchId,
				row.userId,
				todayDate
			)
			syncLeaderstats(session)
			-- Persist promptly: a crash right after the match should not lose
			-- the grants. saveProfile retries on its own; Studio without API
			-- access degrades to in-memory (warn once).
			task.spawn(saveProfile, row.userId, session.profile)
		end
		table.insert(rows, {
			userId = row.userId,
			name = row.name,
			kills = row.kills,
			score = row.score,
			won = row.won,
			rewards = rewards, -- nil when the player left mid-match (no session)
		})
	end

	local winnerName: string? = nil
	if summary.winner ~= nil then
		for _, row in ipairs(rows) do
			-- Exact key match covers FFA/Duel (the winner is a player key);
			-- Team Duel's winner key ("teamA"/"teamB") matches no player, so
			-- fall back to any row flagged won (a member of the winning side).
			if "p" .. row.userId == summary.winner or row.won == true then
				winnerName = row.name
				break
			end
		end
	end

	matchResultsRemote:FireAllClients({
		matchId = summary.matchId,
		mode = summary.mode,
		winnerName = winnerName,
		players = rows,
	})
end)

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end

KillBus.onKilled(function(killerUserId: number, _victimName: string, _weaponId: string)
	local session = sessions[killerUserId]
	if session then
		Profile.addKill(session.profile)
		syncLeaderstats(session)
	end
end)

Players.PlayerRemoving:Connect(function(player: Player)
	local session = sessions[player.UserId]
	if session then
		SessionRegistry.unregister(player.UserId)
		sessions[player.UserId] = nil
		if TeleportHandoff.consume(player.UserId) then
			-- The teleport router is moving this player to a match server;
			-- the destination server owns the profile from here (a write
			-- from this server could only race it). See TeleportHandoff.
			print(("[ProfileStore] %s handed off to a match server; leave-save skipped"):format(player.Name))
		else
			saveProfile(player.UserId, session.profile)
		end
	end
end)

game:BindToClose(function()
	for userId, session in pairs(sessions) do
		-- Handoff-marked players already left for a match server; their
		-- destination owns the profile (consume keeps both exit paths
		-- consistent even if the mark outlives the shutdown).
		if not TeleportHandoff.consume(userId) then
			saveProfile(userId, session.profile, 1)
		end
	end
end)
