--!strict
local Harness = require("./harness")
local Modes = require("../src/repeatable/Config/Modes")

Harness.test("Duel: first to 5 rounds, 1v1, no mid-join", function()
	local duel = Modes.All.Duel
	Harness.assertEquals(duel.roundsToWin, 5)
	Harness.assertEquals(duel.teamSize, 1)
	Harness.assertEquals(duel.maxPlayers, 2)
	Harness.assertFalse(duel.allowsMidJoin)
end)

Harness.test("FreeForAll: Rivals-style point rules", function()
	local ffa = Modes.All.FreeForAll
	Harness.assertEquals(ffa.pointsToWin, 250)
	Harness.assertEquals(ffa.pointsPerKill, 2)
	Harness.assertEquals(ffa.roundSeconds, 480)
	Harness.assertTrue(ffa.allowsMidJoin)
end)

Harness.test("TeamDuel: up to 5v5, first to 5", function()
	Harness.assertEquals(Modes.All.TeamDuel.maxPlayers, 10)
	Harness.assertEquals(Modes.All.TeamDuel.roundsToWin, 5)
	Harness.assertEquals(Modes.All.TeamDuel.teamSize, 5)
end)

Harness.test("isValid: known and unknown modes", function()
	Harness.assertTrue(Modes.isValid("Duel"))
	Harness.assertTrue(Modes.isValid("TeamDuel"))
	Harness.assertTrue(Modes.isValid("FreeForAll"))
	Harness.assertFalse(Modes.isValid("BattleRoyale"))
	Harness.assertFalse(Modes.isValid(""))
end)

return {}
