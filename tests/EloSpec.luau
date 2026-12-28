--!strict
local Harness = require("./harness")
local Elo = require("../src/repeatable/Util/Elo")

Harness.test("expectedScore: equal ratings give 50%", function()
	Harness.assertNear(Elo.expectedScore(1200, 1200), 0.5, 1e-9)
end)

Harness.test("expectedScore: higher rating is favored", function()
	Harness.assertTrue(Elo.expectedScore(1600, 1200) > 0.5)
	Harness.assertTrue(Elo.expectedScore(1200, 1600) < 0.5)
end)

Harness.test("applyMatch: winner gains, loser loses", function()
	local a, b = Elo.applyMatch(1200, 1200, 1)
	Harness.assertTrue(a > 1200, "winner should gain rating")
	Harness.assertTrue(b < 1200, "loser should lose rating")
end)

Harness.test("applyMatch: total rating is conserved", function()
	local a, b = Elo.applyMatch(1500, 1100, 0)
	Harness.assertNear(a + b, 2600, 1e-9)
end)

Harness.test("update: K factor scales the delta", function()
	local delta = Elo.update(1200, 1200, 1, 16) - 1200
	Harness.assertNear(delta, 8, 1e-9)
end)

Harness.test("applyMatch: upset win gains more than favorite win", function()
	local upsetGain = Elo.update(1000, 1400, 1) - 1000
	local favoriteGain = Elo.update(1400, 1000, 1) - 1400
	Harness.assertTrue(upsetGain > favoriteGain, "upsets should move rating more")
end)

Harness.test("applyMatch: draw between equal ratings is neutral", function()
	local a, b = Elo.applyMatch(1200, 1200, 0.5)
	Harness.assertNear(a, 1200, 1e-9)
	Harness.assertNear(b, 1200, 1e-9)
end)

return {}
