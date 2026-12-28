--!strict
local Harness = require("./harness")
local Grants = require("../src/repeatable/Util/Grants")

Harness.test("makeKey: deterministic and composite", function()
	local k1 = Grants.makeKey("match-42", 7, "keys")
	local k2 = Grants.makeKey("match-42", 7, "keys")
	Harness.assertEquals(k1, k2)
	Harness.assertTrue(k1:find("match%-42") ~= nil, "key should contain matchId")
	Harness.assertTrue(k1:find("keys") ~= nil, "key should contain grantType")
end)

Harness.test("claimOnce: first claim returns key, repeat returns nil", function()
	local processed: { [string]: boolean } = {}
	local key = Grants.makeKey("m1", 1, "xp")
	Harness.assertEquals(Grants.claimOnce(processed, key), key)
	Harness.assertEquals(Grants.claimOnce(processed, key), nil)
	Harness.assertEquals(processed[key], true)
end)

Harness.test("claimOnce: different players/matches are independent", function()
	local processed: { [string]: boolean } = {}
	local k1 = Grants.makeKey("m1", 1, "xp")
	local k2 = Grants.makeKey("m2", 1, "xp")
	local k3 = Grants.makeKey("m1", 2, "xp")
	Harness.assertEquals(Grants.claimOnce(processed, k1), k1)
	Harness.assertEquals(Grants.claimOnce(processed, k2), k2)
	Harness.assertEquals(Grants.claimOnce(processed, k3), k3)
	Harness.assertEquals(Grants.claimOnce(processed, k1), nil)
end)

Harness.test("alreadyGranted: reflects state", function()
	local processed: { [string]: boolean } = {}
	Harness.assertFalse(Grants.alreadyGranted(processed, "k"))
	processed["k"] = true
	Harness.assertTrue(Grants.alreadyGranted(processed, "k"))
end)

return {}
