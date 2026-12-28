--!strict
-- Specs for the pure movement model (Config/Movement).

local Harness = require("./harness")
local Movement = require("../src/repeatable/Config/Movement")

Harness.test("speedFor: ground states map to tuned speeds", function()
	Harness.assertEquals(Movement.speedFor("Walk"), Movement.WalkSpeed)
	Harness.assertEquals(Movement.speedFor("Sprint"), Movement.SprintSpeed)
	Harness.assertEquals(Movement.speedFor("Slide"), Movement.SlideSpeed)
	Harness.assertEquals(Movement.speedFor("Air"), nil, "Air keeps the caller's current speed")
end)

Harness.test("isSlideHop: open at slide start, closes after the window", function()
	Harness.assertTrue(Movement.isSlideHop(0))
	Harness.assertTrue(Movement.isSlideHop(Movement.SlideHopWindow))
	Harness.assertFalse(Movement.isSlideHop(Movement.SlideHopWindow + 0.01))
	Harness.assertFalse(Movement.isSlideHop(-0.1))
end)

Harness.test("isSlideActive: true until the duration elapses", function()
	Harness.assertTrue(Movement.isSlideActive(0))
	Harness.assertTrue(Movement.isSlideActive(Movement.SlideDuration - 0.01))
	Harness.assertFalse(Movement.isSlideActive(Movement.SlideDuration))
end)

Harness.test("canStartSlide: respects the cooldown", function()
	Harness.assertTrue(Movement.canStartSlide(0))
	Harness.assertTrue(Movement.canStartSlide(-0.2))
	Harness.assertFalse(Movement.canStartSlide(0.1))
end)

Harness.test("tuning sanity: slide > sprint > walk, hop window < slide duration", function()
	Harness.assertTrue(Movement.SlideSpeed > Movement.SprintSpeed)
	Harness.assertTrue(Movement.SprintSpeed > Movement.WalkSpeed)
	Harness.assertTrue(Movement.SlideHopWindow < Movement.SlideDuration)
end)

return {}
