--!strict
-- Specs for the pure damage model (Combat/Damage).

local Harness = require("./harness")
local Damage = require("../src/repeatable/Combat/Damage")
local Weapons = require("../src/repeatable/Config/Weapons")

local arKarma = Weapons.ByID["ar_karma"] -- damage 24, headshot 1.5x, range 350
local sniper = Weapons.ByID["sniper_longshot"] -- damage 95, headshot 2.0x, range 1000

Harness.test("zoneForPartName: R6 and R15 mappings", function()
	Harness.assertEquals(Damage.zoneForPartName("Head"), "Head")
	Harness.assertEquals(Damage.zoneForPartName("LeftFoot"), "Legs")
	Harness.assertEquals(Damage.zoneForPartName("RightUpperLeg"), "Legs")
	Harness.assertEquals(Damage.zoneForPartName("HumanoidRootPart"), "Body")
	Harness.assertEquals(Damage.zoneForPartName("UpperTorso"), "Body")
end)

Harness.test("compute: body shot at close range = base damage", function()
	Harness.assertEquals(Damage.compute(arKarma, "Body", 10), 24)
end)

Harness.test("compute: headshot applies the weapon multiplier", function()
	Harness.assertEquals(Damage.compute(arKarma, "Head", 10), 36)
	Harness.assertNear(Damage.compute(sniper, "Head", 10), 190, 0.001)
end)

Harness.test("compute: legs are reduced", function()
	Harness.assertNear(Damage.compute(arKarma, "Legs", 10), 24 * 0.85, 0.001)
end)

Harness.test("falloff: full until start distance, minimum at range, clamped beyond", function()
	Harness.assertEquals(Damage.falloffMultiplier(100, 350), 1) -- start = 175
	Harness.assertEquals(Damage.falloffMultiplier(350, 350), Damage.FALLOFF_MIN_MULTIPLIER)
	Harness.assertEquals(Damage.falloffMultiplier(9000, 350), Damage.FALLOFF_MIN_MULTIPLIER)
	-- Midpoint between start distance and range = halfway to the minimum.
	Harness.assertNear(Damage.falloffMultiplier(262.5, 350), 0.85, 0.001)
end)

Harness.test("compute: falloff applies on top of zone multipliers", function()
	-- Sniper at 1000 studs (max range), body: 95 * 0.7 = 66.5
	Harness.assertNear(Damage.compute(sniper, "Body", 1000), 66.5, 0.001)
	-- Same shot at close range: full 95.
	Harness.assertEquals(Damage.compute(sniper, "Body", 100), 95)
end)

return {}
