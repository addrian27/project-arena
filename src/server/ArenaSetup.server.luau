--!strict
-- Builds the Phase 1 greybox arena from repeatable/Config/Arena data at
-- server start. Keeping the layout as pure data (validated + tested) means
-- the greybox is reviewable and swap-friendly when the real map lands.

print("[ProjectArena] ArenaSetup script started")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Arena = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Arena"))

local ok, err = Arena.validate()
if not ok then
	error("Arena config invalid: " .. tostring(err), 0)
end

local arenaFolder = Instance.new("Folder")
arenaFolder.Name = "Arena"
-- Parent immediately: if any later decorative step errors, the floor and
-- parts already exist, and the red error shows exactly where it died.
arenaFolder.Parent = Workspace

local function makePart(spec: Arena.PartSpec, parent: Instance): BasePart
	local part = Instance.new("Part")
	part.Name = spec.name
	part.Anchored = true
	part.CanCollide = true
	part.Size = Vector3.new(spec.size.x, spec.size.y, spec.size.z)
	part.CFrame = CFrame.new(spec.position.x, spec.position.y, spec.position.z)
	local colorOk, color = pcall(Color3.fromHex, spec.color)
	part.Color = if colorOk then color else Color3.fromRGB(120, 130, 145)
	part.Material = Enum.Material.Concrete
	part.Parent = parent
	return part
end

makePart(Arena.Floor, arenaFolder)
for _, spec in ipairs(Arena.Parts) do
	makePart(spec, arenaFolder)
end

-- Floor grid: thin non-colliding lines every GridSpacing studs. Gives the
-- flat greybox a motion/scale reference (playtest feedback: "no sense of
-- moving in space"). Non-colliding and non-querying so shots and movement
-- ignore them.
local gridColor = Color3.fromRGB(119, 131, 154)
local gridColorOk, gridCol = pcall(Color3.fromHex, Arena.GridColor)
if gridColorOk then
	gridColor = gridCol
end
local halfX = Arena.Floor.size.x / 2
local halfZ = Arena.Floor.size.z / 2
for x = -halfX, halfX, Arena.GridSpacing do
	local line = Instance.new("Part")
	line.Name = "Grid_X_" .. x
	line.Size = Vector3.new(0.2, 0.12, halfZ * 2)
	line.CFrame = CFrame.new(x, 0.08, 0)
	line.Anchored = true
	line.CanCollide = false
	line.CanQuery = false
	line.Color = gridColor
	line.Material = Enum.Material.SmoothPlastic
	line.Parent = arenaFolder
end
for z = -halfZ, halfZ, Arena.GridSpacing do
	local line = Instance.new("Part")
	line.Name = "Grid_Z_" .. z
	line.Size = Vector3.new(halfX * 2, 0.12, 0.2)
	line.CFrame = CFrame.new(0, 0.08, z)
	line.Anchored = true
	line.CanCollide = false
	line.CanQuery = false
	line.Color = gridColor
	line.Material = Enum.Material.SmoothPlastic
	line.Parent = arenaFolder
end

-- Spawn markers: SpawnLocations keep Phase 2 match logic simple; Phase 1
-- respawn placement is handled manually by CombatService. Each trigger gets
-- a visible pad on the floor so players can see where spawns are.
for i, spawn in ipairs(Arena.Spawns) do
	local spawnLocation = Instance.new("SpawnLocation")
	spawnLocation.Name = "Spawn_" .. i
	spawnLocation.Anchored = true
	spawnLocation.Neutral = true
	spawnLocation.Duration = 0
	spawnLocation.AllowTeamChangeOnDeath = false
	spawnLocation.Transparency = 1
	spawnLocation.CanCollide = false
	spawnLocation.CFrame = CFrame.new(spawn.x, spawn.y, spawn.z)
	spawnLocation.Parent = arenaFolder

	local pad = Instance.new("Part")
	pad.Name = "SpawnPad_" .. i
	pad.Size = Vector3.new(8, 0.15, 8)
	pad.CFrame = CFrame.new(spawn.x, 0.075, spawn.z)
	pad.Anchored = true
	pad.CanCollide = false
	pad.CanQuery = false
	pad.Color = Color3.fromRGB(46, 134, 222)
	pad.Material = Enum.Material.SmoothPlastic
	pad.Transparency = 0.25
	pad.Parent = arenaFolder
end

-- Build marker: a floating sign so playtests can verify at a glance which
-- build is running. Playtest feedback loops kept hitting stale Studio
-- windows showing an old in-memory copy; the sign makes that visible.
-- If you do not see this sign, you are not running this build.
local BUILD_MARKER = "BUILD v3 - 2026-12-28 (muzzle fix + robust arena + corner build tag)"

local signAnchor = Instance.new("Part")
signAnchor.Name = "BuildSign"
signAnchor.Size = Vector3.new(1, 1, 1)
signAnchor.CFrame = CFrame.new(0, 16, 0)
signAnchor.Anchored = true
signAnchor.CanCollide = false
signAnchor.CanQuery = false
signAnchor.Transparency = 1
signAnchor.Parent = arenaFolder

local sign = Instance.new("BillboardGui")
sign.Name = "BuildSignGui"
sign.Size = UDim2.new(12, 0, 1.4, 0)
sign.StudsOffset = Vector3.new(0, 1.2, 0)
sign.Adornee = signAnchor
sign.AlwaysOnTop = true
sign.MaxDistance = 1000
sign.Parent = signAnchor

local signText = Instance.new("TextLabel")
signText.Name = "Text"
signText.Size = UDim2.fromScale(1, 1)
signText.BackgroundTransparency = 1
signText.TextColor3 = Color3.fromRGB(120, 220, 255)
signText.TextScaled = true
signText.Font = Enum.Font.GothamBold
signText.Text = BUILD_MARKER
signText.Parent = sign

print("[ProjectArena] " .. BUILD_MARKER)
print(("[ProjectArena] arena built: floor + %d parts + grid + %d spawn pads"):format(#Arena.Parts, #Arena.Spawns))
