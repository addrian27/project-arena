--!strict
-- Greybox arena layout (Phase 1): pure data + validation.
-- The server builds these parts at runtime (ArenaSetup); keeping the layout
-- as data makes it reviewable, headless-testable, and easy to iterate on.

local Arena = {}

export type Vec3 = { x: number, y: number, z: number }

export type PartSpec = {
	name: string,
	position: Vec3,
	size: Vec3,
	color: string, -- hex "#RRGGBB"; the server maps this to Color3
}

-- Arena bounds used by validation (studs).
Arena.EXTENTS = { minX = -65, maxX = 65, minZ = -45, maxZ = 45, minY = -5, maxY = 25 }

local function part(name: string, position: Vec3, size: Vec3, color: string): PartSpec
	return { name = name, position = position, size = size, color = color }
end

Arena.Floor = part("Floor", { x = 0, y = -0.5, z = 0 }, { x = 120, y = 1, z = 80 }, "#3A3F47")

Arena.Parts = {
	-- Perimeter walls
	part("Wall_North", { x = 0, y = 4.5, z = -40 }, { x = 120, y = 10, z = 1 }, "#565E6B"),
	part("Wall_South", { x = 0, y = 4.5, z = 40 }, { x = 120, y = 10, z = 1 }, "#565E6B"),
	part("Wall_West", { x = -60, y = 4.5, z = 0 }, { x = 1, y = 10, z = 80 }, "#565E6B"),
	part("Wall_East", { x = 60, y = 4.5, z = 0 }, { x = 1, y = 10, z = 80 }, "#565E6B"),
	-- Central cover spine
	part("Cover_Center", { x = 0, y = 2.5, z = 0 }, { x = 2, y = 5, z = 24 }, "#8A94A6"),
	-- Cover crates
	part("Crate_A", { x = -20, y = 1.5, z = -12 }, { x = 6, y = 3, z = 6 }, "#A67C52"),
	part("Crate_B", { x = 20, y = 1.5, z = 12 }, { x = 6, y = 3, z = 6 }, "#A67C52"),
	part("Crate_C", { x = -20, y = 1.5, z = 12 }, { x = 6, y = 3, z = 6 }, "#A67C52"),
	part("Crate_D", { x = 20, y = 1.5, z = -12 }, { x = 6, y = 3, z = 6 }, "#A67C52"),
	-- Low side-lane walls
	part("Lane_West", { x = -40, y = 1.5, z = 0 }, { x = 2, y = 3, z = 30 }, "#6B7585"),
	part("Lane_East", { x = 40, y = 1.5, z = 0 }, { x = 2, y = 3, z = 30 }, "#6B7585"),
}

Arena.Spawns = {
	{ x = -48, y = 3, z = -30 },
	{ x = 48, y = 3, z = 30 },
	{ x = -48, y = 3, z = 30 },
	{ x = 48, y = 3, z = 30 },
}

-- Floor grid overlay (geometry rendered by ArenaSetup): spacing in studs
-- plus the line color. A featureless floor gives players no motion or
-- scale reference (playtest feedback round 1), so the greybox gets one.
Arena.GridSpacing = 10
Arena.GridColor = "#77839A"

local function checkSpec(spec: PartSpec, label: string): (boolean, string?)
	if #spec.name == 0 then
		return false, label .. ": empty name"
	end
	if spec.size.x <= 0 or spec.size.y <= 0 or spec.size.z <= 0 then
		return false, label .. " (" .. spec.name .. "): non-positive size"
	end
	local p = spec.position
	if p.x < Arena.EXTENTS.minX or p.x > Arena.EXTENTS.maxX then
		return false, label .. " (" .. spec.name .. "): x outside arena extents"
	end
	if p.z < Arena.EXTENTS.minZ or p.z > Arena.EXTENTS.maxZ then
		return false, label .. " (" .. spec.name .. "): z outside arena extents"
	end
	if p.y < Arena.EXTENTS.minY or p.y > Arena.EXTENTS.maxY then
		return false, label .. " (" .. spec.name .. "): y outside arena extents"
	end
	return true, nil
end

function Arena.validate(): (boolean, string?)
	local okFloor, errFloor = checkSpec(Arena.Floor, "Floor")
	if not okFloor then
		return false, errFloor
	end
	for i, spec in ipairs(Arena.Parts) do
		local ok, err = checkSpec(spec, "Part #" .. i)
		if not ok then
			return false, err
		end
	end
	if #Arena.Spawns < 2 then
		return false, "need at least 2 spawn points"
	end
	for i, s in ipairs(Arena.Spawns) do
		if s.y <= 0 then
			return false, "spawn #" .. i .. " must be above the floor"
		end
		if
			s.x < Arena.EXTENTS.minX
			or s.x > Arena.EXTENTS.maxX
			or s.z < Arena.EXTENTS.minZ
			or s.z > Arena.EXTENTS.maxZ
		then
			return false, "spawn #" .. i .. " outside arena extents"
		end
	end
	return true, nil
end

return Arena
