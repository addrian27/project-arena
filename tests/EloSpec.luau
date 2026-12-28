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

Harness.test("resolveSides: 1v1 winner and loser deltas mirror", function()
	local deltas = Elo.resolveSides({ teamA = { 1200 }, teamB = { 1200 } }, "teamA")
	Harness.assertEquals(deltas["teamA"], 16, "winner gains 16 at equal ratings")
	Harness.assertEquals(deltas["teamB"], -16, "loser loses 16 at equal ratings")
end)

Harness.test("resolveSides: team averages decide the swap", function()
	-- 5x1400 vs 5x1000: the heavy favorite wins, but gains far less than
	-- the 1v1 case because the side average is what gets scored.
	local deltas = Elo.resolveSides({
		strong = { 1400, 1400, 1400, 1400, 1400 },
		weak = { 1000, 1000, 1000, 1000, 1000 },
	}, "strong")
	Harness.assertEquals(deltas["strong"], 3, "favorite average gains a few points")
	Harness.assertEquals(deltas["weak"], -3, "underdog average loses the same")
end)

Harness.test("resolveSides: draw or unknown winner pays nobody", function()
	local sides = { teamA = { 1200 }, teamB = { 1200 } }
	local drawCount = 0
	for _ in pairs(Elo.resolveSides(sides, nil)) do
		drawCount += 1
	end
	Harness.assertEquals(drawCount, 0, "a draw returns no deltas")
	local unknownCount = 0
	for _ in pairs(Elo.resolveSides(sides, "teamC")) do
		unknownCount += 1
	end
	Harness.assertEquals(unknownCount, 0, "an unknown winner side pays nobody")
	local emptyCount = 0
	for _ in pairs(Elo.resolveSides({ teamA = {}, teamB = { 1200 } }, "teamA")) do
		emptyCount += 1
	end
	Harness.assertEquals(emptyCount, 0, "an empty winner side pays nobody")
end)

return {}
