--!strict
-- Phase 3a economy: idempotent match rewards (GAME_PLAN §4 step 8, §8).
-- Pure module — no Roblox APIs, same rule as Profile/MatchState: the server
-- drives this with real players and a real clock; everything computed here is
-- deterministic given its inputs. Requires Profile (match accounting) and
-- Grants (claim-once bookkeeping); both are pure, so no cycles.
--
-- One finished match = one grant per player, keyed by the match UUID. A retry
-- (crash recovery, re-delivery) finds the key in profile.processed and is a
-- no-op, so keys/XP can never be double-granted.

local Profile = require("./Profile")
local Grants = require("../Util/Grants")

local Rewards = {}

-- Linear level curve: level 1 at 0 XP, one level per XP_PER_LEVEL. Cheap to
-- reason about and to invert; a curved ladder can replace this later without
-- touching callers (level is always derived from total XP).
Rewards.XP_PER_LEVEL = 500

-- Reward tunables — the single place to balance the economy. Specs assert
-- against these values; change them here, not in tests.
Rewards.CONFIG = {
	keysPerWin = 50,
	keysPerLoss = 20,
	keysPerKill = 2,
	killBonusCap = 20, -- max keys from kills in one match
	firstWinOfDayKeys = 100,
	xpPerWin = 200,
	xpPerLoss = 75,
	xpPerKill = 10,
}

export type MatchInfo = {
	-- true = this player won; false = lost; nil = draw/unknown (no win/loss keys)
	won: boolean?,
	-- eliminations by this player during the match (negative treated as 0)
	kills: number,
	-- nil for unrated modes (FFA in Phase 3a); Elo delta for Duel in Phase 3b
	mmrDelta: number?,
}

export type GrantSummary = {
	-- true when this (matchId, player) was already granted — everything is 0
	alreadyProcessed: boolean,
	keysEarned: number, -- total keys added (win/loss + kill bonus + first win)
	xpEarned: number,
	firstWin: boolean, -- first win of the day was applied
	levelsGained: number,
	newLevel: number,
	newKeys: number,
	newXp: number,
	-- MMR delta actually applied (reflects Profile.recordMatch clamping)
	mmrDeltaApplied: number,
}

-- Level for a total XP amount. Pure.
function Rewards.levelForXp(xp: number): number
	return 1 + math.floor(math.max(0, xp) / Rewards.XP_PER_LEVEL)
end

-- Applies one finished match to a profile, exactly once per (matchId, player).
-- Mutates the profile in place — the server's ProfileStore is the single
-- owner of cached profiles. `todayDate` ("YYYY-MM-DD", UTC) is injected so
-- the first-win-of-the-day rule stays testable without a clock.
function Rewards.applyMatch(
	profile: Profile.Profile,
	info: MatchInfo,
	matchId: string,
	userId: number,
	todayDate: string
): GrantSummary
	local grantKey = Grants.makeKey(matchId, userId, "match")
	if Grants.alreadyGranted(profile.processed, grantKey) then
		return {
			alreadyProcessed = true,
			keysEarned = 0,
			xpEarned = 0,
			firstWin = false,
			levelsGained = 0,
			newLevel = profile.level,
			newKeys = profile.keys,
			newXp = profile.xp,
			mmrDeltaApplied = 0,
		}
	end

	local cfg = Rewards.CONFIG
	local kills = math.max(0, math.floor(info.kills))

	local participationKeys: number
	if info.won == true then
		participationKeys = cfg.keysPerWin
	elseif info.won == false then
		participationKeys = cfg.keysPerLoss
	else
		participationKeys = 0
	end
	local killKeys = math.min(cfg.killBonusCap, kills * cfg.keysPerKill)

	local firstWin = false
	if info.won == true and profile.questState.lastFirstWinDate ~= todayDate then
		firstWin = true
		profile.questState.lastFirstWinDate = todayDate
	end
	local firstWinKeys = if firstWin then cfg.firstWinOfDayKeys else 0

	local participationXp: number
	if info.won == true then
		participationXp = cfg.xpPerWin
	elseif info.won == false then
		participationXp = cfg.xpPerLoss
	else
		participationXp = 0
	end
	local xpEarned = participationXp + kills * cfg.xpPerKill

	local oldLevel = profile.level
	local mmrBefore = profile.rank.mmr

	profile.keys += participationKeys + killKeys + firstWinKeys
	profile.xp += xpEarned
	profile.level = Rewards.levelForXp(profile.xp)

	-- Match accounting (matches/wins/losses + MMR) lives in Profile.
	Profile.recordMatch(profile, { won = info.won, mmrDelta = info.mmrDelta })

	-- Mark processed only after the grants landed, so a mid-apply failure
	-- leaves the match re-grantable instead of silently lost.
	Grants.claimOnce(profile.processed, grantKey)

	return {
		alreadyProcessed = false,
		keysEarned = participationKeys + killKeys + firstWinKeys,
		xpEarned = xpEarned,
		firstWin = firstWin,
		levelsGained = math.max(0, profile.level - oldLevel),
		newLevel = profile.level,
		newKeys = profile.keys,
		newXp = profile.xp,
		mmrDeltaApplied = profile.rank.mmr - mmrBefore,
	}
end

return Rewards
