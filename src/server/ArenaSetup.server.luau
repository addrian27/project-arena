--!strict
-- Builds the Phase 1 greybox arena from repeatable/Config/Arena data at
-- server start. Keeping the layout as pure data (validated + tested) means
-- the greybox is reviewable and swap-friendly when the real map lands.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Arena = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Arena"))

local ok, err = Arena.validate()
if not ok then
	error("Arena config invalid: " .. tostring(err), 0)
end

local arenaFolder = Instance.new("Folder")
arenaFolder.Name = "Arena"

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

-- Spawn markers: SpawnLocations keep Phase 2 match logic simple; Phase 1
-- respawn placement is handled manually by CombatService.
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
end

arenaFolder.Parent = Workspace
