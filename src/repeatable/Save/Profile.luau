--!strict
-- Player profile (GAME_PLAN §5.1): the persisted data shape plus the pure
-- operations on it. No Roblox APIs and no cross-module requires (same rule
-- as MatchState): the server's ProfileStore loads, sanitizes, and saves
-- these tables via DataStore, and every stats mutation goes through this
-- module so clamping rules live in exactly one place.
--
-- Phase 2c scope: the full §5.1 schema exists with defaults; only kills,
-- deaths, matches, wins/losses, and MMR actually change yet. Currency grants,
-- unlocks, and cosmetics wire in with the results screen (Phase 3, §4.8).

local Profile = {}

Profile.SCHEMA_VERSION = 1
Profile.STARTING_MMR = 1200

-- Mirror of Config/Ranks RankTier names (Profile cannot require Ranks — see
-- header). The server always derives the *displayed* tier from mmr; the
-- stored tier is informational only.
local VALID_TIERS: { [string]: boolean } = {
	Bronze = true,
	Silver = true,
	Gold = true,
	Platinum = true,
	Diamond = true,
	Rival = true,
	Legend = true,
}

export type Rank = {
	tier: string,
	mmr: number,
	season: number,
}

export type Stats = {
	kills: number,
	deaths: number,
	matches: number,
	wins: number,
	losses: number,
}

export type Profile = {
	version: number,
	keys: number,
	gems: number,
	xp: number,
	level: number,
	rank: Rank,
	ownedWeapons: { [string]: boolean },
	equipped: { [string]: string },
	cosmetics: { [string]: any },
	pass: { owned: boolean, tier: number, premiumTrack: boolean },
	stats: Stats,
	settings: { [string]: any },
	questState: { [string]: any },
	bans: { strikes: number },
	-- Idempotency bookkeeping (Util/Grants): grant keys already applied for
	-- this profile. Additive field — profiles stored without it still load
	-- (validate fills in an empty table), so SCHEMA_VERSION stays 1.
	processed: { [string]: boolean },
}

export type MatchResult = {
	-- nil = no winner recorded (e.g. a draw or an FFA timeout with no top scorer)
	won: boolean?,
	-- Computed by the caller (Elo module); Profile stays arithmetic-only.
	mmrDelta: number?,
}

function Profile.new(): Profile
	return {
		version = Profile.SCHEMA_VERSION,
		keys = 0,
		gems = 0,
		xp = 0,
		level = 1,
		rank = {
			tier = "Bronze",
			mmr = Profile.STARTING_MMR,
			season = 1,
		},
		-- Economy phase gates weapons; playtest builds grant everything
		-- directly (see WeaponClient), so the owned map starts empty.
		ownedWeapons = {},
		equipped = {},
		cosmetics = {},
		pass = { owned = false, tier = 0, premiumTrack = false },
		stats = { kills = 0, deaths = 0, matches = 0, wins = 0, losses = 0 },
		settings = {},
		questState = {},
		bans = { strikes = 0 },
		processed = {},
	}
end

-- Sanitizes a number coming from the datastore: non-finite/non-numeric falls
-- back, values below the floor clamp to it, and stats stay integers.
local function sanitizeNumber(value: any, fallback: number, floorValue: number?): number
	if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return fallback
	end
	local n = value :: number
	if floorValue ~= nil and n < floorValue then
		return floorValue
	end
	return math.floor(n)
end

-- Sanitizes stored data into a valid profile, or returns (nil, reason).
-- v1 is the first schema: any other version is rejected (the server then
-- falls back to a fresh profile and warns). Migration hooks land when the
-- schema changes.
function Profile.validate(data: any): (Profile?, string?)
	if type(data) ~= "table" then
		return nil, "profile is not a table"
	end
	local raw = data :: { [string]: any }
	if raw.version ~= Profile.SCHEMA_VERSION then
		return nil,
			("unsupported schema version %s (expected %d)"):format(tostring(raw.version), Profile.SCHEMA_VERSION)
	end

	local statsRaw: { [string]: any } = if type(raw.stats) == "table" then raw.stats :: { [string]: any } else {}
	local rankRaw: { [string]: any } = if type(raw.rank) == "table" then raw.rank :: { [string]: any } else {}
	local passRaw: { [string]: any } = if type(raw.pass) == "table" then raw.pass :: { [string]: any } else {}
	local bansRaw: { [string]: any } = if type(raw.bans) == "table" then raw.bans :: { [string]: any } else {}

	local tier = "Bronze"
	if type(rankRaw.tier) == "string" and VALID_TIERS[rankRaw.tier :: string] then
		tier = rankRaw.tier :: string
	end

	local profile: Profile = {
		version = Profile.SCHEMA_VERSION,
		keys = sanitizeNumber(raw.keys, 0, 0),
		gems = sanitizeNumber(raw.gems, 0, 0),
		xp = sanitizeNumber(raw.xp, 0, 0),
		level = math.max(1, sanitizeNumber(raw.level, 1, 1)),
		rank = {
			tier = tier,
			mmr = sanitizeNumber(rankRaw.mmr, Profile.STARTING_MMR, 0),
			season = sanitizeNumber(rankRaw.season, 1, 1),
		},
		ownedWeapons = if type(raw.ownedWeapons) == "table" then raw.ownedWeapons :: { [string]: boolean } else {},
		equipped = if type(raw.equipped) == "table" then raw.equipped :: { [string]: string } else {},
		cosmetics = if type(raw.cosmetics) == "table" then raw.cosmetics :: { [string]: any } else {},
		pass = {
			owned = passRaw.owned == true,
			tier = sanitizeNumber(passRaw.tier, 0, 0),
			premiumTrack = passRaw.premiumTrack == true,
		},
		stats = {
			kills = sanitizeNumber(statsRaw.kills, 0, 0),
			deaths = sanitizeNumber(statsRaw.deaths, 0, 0),
			matches = sanitizeNumber(statsRaw.matches, 0, 0),
			wins = sanitizeNumber(statsRaw.wins, 0, 0),
			losses = sanitizeNumber(statsRaw.losses, 0, 0),
		},
		settings = if type(raw.settings) == "table" then raw.settings :: { [string]: any } else {},
		questState = if type(raw.questState) == "table" then raw.questState :: { [string]: any } else {},
		bans = { strikes = sanitizeNumber(bansRaw.strikes, 0, 0) },
		processed = if type(raw.processed) == "table" then raw.processed :: { [string]: boolean } else {},
	}
	return profile, nil
end

-- Live stat bumps (Phase 2c: kills come from the KillBus, deaths from the
-- character's Died event). Mutates in place — the server's ProfileStore is
-- the single owner of cached profiles.
function Profile.addKill(profile: Profile)
	profile.stats.kills += 1
end

function Profile.addDeath(profile: Profile)
	profile.stats.deaths += 1
end

-- Applies a finished match (results screen, Phase 3). Mutates in place.
function Profile.recordMatch(profile: Profile, result: MatchResult)
	profile.stats.matches += 1
	if result.won == true then
		profile.stats.wins += 1
	elseif result.won == false then
		profile.stats.losses += 1
	end

	local delta = result.mmrDelta
	if type(delta) ~= "number" or delta ~= delta or delta == math.huge or delta == -math.huge then
		delta = 0
	end
	profile.rank.mmr = math.max(0, profile.rank.mmr + math.floor(delta :: number))
end

return Profile
