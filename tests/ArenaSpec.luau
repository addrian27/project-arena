--!strict
-- Specs for the greybox arena data (Config/Arena).

local Harness = require("./harness")
local Arena = require("../src/repeatable/Config/Arena")

Harness.test("validate: the shipped arena data is valid", function()
	local ok, err = Arena.validate()
	Harness.assertTrue(ok, err or "arena invalid")
end)

Harness.test("layout: floor, a real greybox of parts, and at least 2 spawns", function()
	Harness.assertEquals(Arena.Floor.name, "Floor")
	Harness.assertTrue(#Arena.Parts >= 8, "expected a real greybox layout")
	Harness.assertTrue(#Arena.Spawns >= 2)
end)

Harness.test("validate: catches parts outside the extents", function()
	local original = Arena.Parts[1]
	local broken: Arena.PartSpec = {
		name = original.name,
		position = { x = 9999, y = 1, z = 0 },
		size = original.size,
		color = original.color,
	}
	local saved = Arena.Parts[1]
	Arena.Parts[1] = broken
	local ok, err = Arena.validate()
	Arena.Parts[1] = saved -- restore immediately; tests run sequentially
	Harness.assertFalse(ok)
	Harness.assertTrue(err ~= nil and #err > 0)
end)

return {}
