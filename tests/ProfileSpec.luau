--!strict
local Harness = require("./harness")
local Profile = require("../src/repeatable/Save/Profile")

Harness.test("new: defaults round-trip through validate", function()
	local profile = Profile.new()
	local sanitized, err = Profile.validate(profile)
	Harness.assertTrue(sanitized ~= nil, err or "unknown error")
	Harness.assertEquals(sanitized and sanitized.version, Profile.SCHEMA_VERSION)
end)

Harness.test("new: sane starting values", function()
	local profile = Profile.new()
	Harness.assertEquals(profile.version, 1)
	Harness.assertEquals(profile.stats.kills, 0)
	Harness.assertEquals(profile.stats.deaths, 0)
	Harness.assertEquals(profile.stats.matches, 0)
	Harness.assertEquals(profile.stats.wins, 0)
	Harness.assertEquals(profile.stats.losses, 0)
	Harness.assertEquals(profile.rank.mmr, Profile.STARTING_MMR)
	Harness.assertEquals(profile.level, 1)
	Harness.assertEquals(profile.keys, 0)
end)

Harness.test("validate: rejects non-table data", function()
	Harness.assertTrue(Profile.validate("nope") == nil, "string rejected")
	Harness.assertTrue(Profile.validate(42) == nil, "number rejected")
	Harness.assertTrue(Profile.validate(nil) == nil, "nil rejected")
end)

Harness.test("validate: rejects unsupported schema versions", function()
	Harness.assertTrue(Profile.validate({ version = 2 }) == nil, "future version rejected")
	Harness.assertTrue(Profile.validate({ version = "1" }) == nil, "string version rejected")
	Harness.assertTrue(Profile.validate({}) == nil, "missing version rejected")
end)

Harness.test("validate: clamps negatives and non-finite numbers", function()
	local profile = Profile.new()
	profile.stats.kills = -5
	profile.keys = math.huge
	profile.rank.mmr = -100
	profile.level = 0
	local sanitized, err = Profile.validate(profile)
	Harness.assertTrue(sanitized ~= nil, err or "unknown error")
	if sanitized then
		Harness.assertEquals(sanitized.stats.kills, 0, "negative kills clamp to 0")
		Harness.assertEquals(sanitized.keys, 0, "non-finite keys fall back")
		Harness.assertEquals(sanitized.rank.mmr, 0, "negative mmr clamps to 0")
		Harness.assertEquals(sanitized.level, 1, "level floor is 1")
	end
end)

Harness.test("validate: tolerates missing sub-tables", function()
	local sanitized, err = Profile.validate({ version = 1 })
	Harness.assertTrue(sanitized ~= nil, err or "unknown error")
	if sanitized then
		Harness.assertEquals(sanitized.stats.kills, 0)
		Harness.assertEquals(sanitized.rank.mmr, Profile.STARTING_MMR)
		Harness.assertEquals(sanitized.bans.strikes, 0)
		Harness.assertEquals(sanitized.pass.owned, false)
	end
end)

Harness.test("validate: keeps valid tiers, replaces invalid ones", function()
	local gold = Profile.new()
	gold.rank.tier = "Gold"
	local sanitizedGold = Profile.validate(gold)
	Harness.assertTrue(sanitizedGold ~= nil)
	if sanitizedGold then
		Harness.assertEquals(sanitizedGold.rank.tier, "Gold")
	end

	local bogus = Profile.new()
	bogus.rank.tier = "Mythical"
	local sanitizedBogus = Profile.validate(bogus)
	Harness.assertTrue(sanitizedBogus ~= nil)
	if sanitizedBogus then
		Harness.assertEquals(sanitizedBogus.rank.tier, "Bronze")
	end
end)

Harness.test("addKill/addDeath: bump stats", function()
	local profile = Profile.new()
	Profile.addKill(profile)
	Profile.addKill(profile)
	Profile.addDeath(profile)
	Harness.assertEquals(profile.stats.kills, 2)
	Harness.assertEquals(profile.stats.deaths, 1)
end)

Harness.test("recordMatch: accounts matches, wins, and losses", function()
	local profile = Profile.new()
	Profile.recordMatch(profile, { won = true, mmrDelta = 20 })
	Profile.recordMatch(profile, { won = false, mmrDelta = -15 })
	Profile.recordMatch(profile, {})
	Harness.assertEquals(profile.stats.matches, 3)
	Harness.assertEquals(profile.stats.wins, 1)
	Harness.assertEquals(profile.stats.losses, 1)
	Harness.assertEquals(profile.rank.mmr, Profile.STARTING_MMR + 5)
end)

Harness.test("recordMatch: mmr floors at zero", function()
	local profile = Profile.new()
	profile.rank.mmr = 100
	Profile.recordMatch(profile, { won = false, mmrDelta = -500 })
	Harness.assertEquals(profile.rank.mmr, 0)
end)

Harness.test("recordMatch: ignores non-numeric mmr deltas", function()
	local profile = Profile.new()
	Profile.recordMatch(profile, { won = true, mmrDelta = "20" :: any })
	Harness.assertEquals(profile.rank.mmr, Profile.STARTING_MMR)
	Profile.recordMatch(profile, { won = true, mmrDelta = 0 / 0 })
	Harness.assertEquals(profile.rank.mmr, Profile.STARTING_MMR)
	Harness.assertEquals(profile.stats.matches, 2)
end)

return {}
