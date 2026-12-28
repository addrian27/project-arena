--!strict
local Harness = require("./harness")
local Ranks = require("../src/repeatable/Config/Ranks")

Harness.test("tierForMMR: boundaries are inclusive at the lower edge", function()
	Harness.assertEquals(Ranks.tierForMMR(0), "Bronze")
	Harness.assertEquals(Ranks.tierForMMR(1099), "Bronze")
	Harness.assertEquals(Ranks.tierForMMR(1100), "Silver")
	Harness.assertEquals(Ranks.tierForMMR(1249), "Silver")
	Harness.assertEquals(Ranks.tierForMMR(1250), "Gold")
	Harness.assertEquals(Ranks.tierForMMR(1949), "Rival")
	Harness.assertEquals(Ranks.tierForMMR(1950), "Legend")
end)

Harness.test("tierForMMR: clamps extremes", function()
	Harness.assertEquals(Ranks.tierForMMR(-500), "Bronze")
	Harness.assertEquals(Ranks.tierForMMR(9999), "Legend")
end)

Harness.test("tiers: monotonically increasing thresholds", function()
	local last = -1
	for _, tier in ipairs(Ranks.Tiers) do
		Harness.assertTrue(tier.minMMR > last, "tier " .. tier.name .. " out of order")
		last = tier.minMMR
	end
end)

return {}
