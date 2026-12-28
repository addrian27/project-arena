--!strict
local Harness = require("./harness")
local Weapons = require("../src/repeatable/Config/Weapons")

Harness.test("validateAll: shipped config is valid", function()
	local ok, err = Weapons.validateAll()
	Harness.assertTrue(ok, err or "unknown error")
end)

Harness.test("catalog: at least 10 weapons with unique ids", function()
	Harness.assertTrue(#Weapons.All >= 10, "expected >= 10 weapons")
	local seen: { [string]: boolean } = {}
	for _, w in ipairs(Weapons.All) do
		Harness.assertFalse(seen[w.id], "duplicate id: " .. w.id)
		seen[w.id] = true
	end
end)

Harness.test("lookup: ByID matches All", function()
	for _, w in ipairs(Weapons.All) do
		Harness.assertEquals(Weapons.ByID[w.id], w, "ByID mismatch for " .. w.id)
	end
end)

-- Returns a mutated shallow copy of the first weapon (does not touch All).
local function mutate(field: string, value: any): any
	local copy = { Weapons.All[1] }
	(copy :: any)[field] = value
	return copy
end

Harness.test("validate: rejects bad fields", function()
	local base = Weapons.All[1]
	Harness.assertTrue(Weapons.validate(base))
	Harness.assertFalse(Weapons.validate(mutate("damage", -5)))
	Harness.assertFalse(Weapons.validate(mutate("fireRateRpm", 0)))
	Harness.assertFalse(Weapons.validate(mutate("headshotMultiplier", 0.5)))
	Harness.assertFalse(Weapons.validate(mutate("rangeStuds", 0)))
	Harness.assertFalse(Weapons.validate(mutate("category", "Laser")))
	Harness.assertFalse(Weapons.validate(mutate("tier", "Mythic")))
	Harness.assertFalse(Weapons.validate(mutate("id", "")))
end)

return {}
