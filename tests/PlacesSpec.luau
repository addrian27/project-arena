--!strict
local Harness = require("./harness")
local Places = require("../src/repeatable/Config/Places")

Harness.test("hub place ID is the published hub", function()
	Harness.assertEquals(Places.hub, 71176590881643)
end)

Harness.test("per-mode places stay nil until published (single-place pattern)", function()
	Harness.assertEquals(Places.matchDuel, nil)
	Harness.assertEquals(Places.matchPublic, nil)
end)

return {}
