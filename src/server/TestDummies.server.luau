--!strict
-- Phase 1 feel-test targets: spawns anchored dummy rigs that the combat
-- service can damage (they carry a TestDummy attribute — see
-- CombatService.server.luau). Pure test scaffolding: real bots/players
-- replace these from Phase 2 on.
--
-- Part names match Damage.zoneForPartName (Head / legs / torso) so zone
-- multipliers and falloff can be felt in playtest.

local Workspace = game:GetService("Workspace")

-- Playtest feedback round 1: at 100 HP dummies died in ~half a second of
-- fire and were then absent for 3 s, which read as "spawn and disappear too
-- fast". More HP for a readable time-to-kill, quicker respawn so the arena
-- never feels empty, and a health bar so damage is visible.
local DUMMY_HEALTH = 300
local RESPAWN_SECONDS = 1.5

-- Base positions on the floor (y = 0 is the floor top). Chosen clear of
-- Cover_Center (x=0, z=-12..12), the crates (+-20, +-12) and the lane
-- walls (x=+-40) — see Config/Arena.luau.
local DUMMY_POSITIONS = {
	Vector3.new(-30, 0, 0),
	Vector3.new(30, 0, 0),
	Vector3.new(0, 0, 26),
}

local BODY_COLOR = Color3.fromRGB(205, 208, 214)
local HEAD_COLOR = Color3.fromRGB(235, 190, 120)

local function spawnDummy(index: number, base: Vector3, parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = "TestDummy_" .. index
	model:SetAttribute("TestDummy", true)

	local function addPart(
		name: string,
		size: Vector3,
		position: Vector3,
		color: Color3,
		transparent: boolean
	): BasePart
		local part = Instance.new("Part")
		part.Name = name
		part.Size = size
		part.Position = position
		part.Anchored = true
		part.CanCollide = not transparent
		part.Material = Enum.Material.SmoothPlastic
		part.Color = color
		if transparent then
			part.Transparency = 1
		end
		part.Parent = model
		return part
	end

	-- Humanoid root: invisible, non-colliding, inside the torso so shots
	-- always resolve against the visible zone parts first.
	local root = addPart("HumanoidRootPart", Vector3.new(1, 1, 1), base + Vector3.new(0, 3, 0), BODY_COLOR, true)
	-- Zone-mapped hitboxes.
	addPart("Head", Vector3.new(1.2, 1.2, 1.2), base + Vector3.new(0, 4.7, 0), HEAD_COLOR, false)
	addPart("UpperTorso", Vector3.new(2, 2, 1), base + Vector3.new(0, 3, 0), BODY_COLOR, false)
	addPart("LeftLeg", Vector3.new(0.8, 2, 0.8), base + Vector3.new(-0.5, 1, 0), BODY_COLOR, false)
	addPart("RightLeg", Vector3.new(0.8, 2, 0.8), base + Vector3.new(0.5, 1, 0), BODY_COLOR, false)

	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = DUMMY_HEALTH
	humanoid.Health = DUMMY_HEALTH
	-- Humanoid must be a direct child of the model (standard rig layout):
	-- CombatService finds it via FindFirstChildOfClass on the hit part's
	-- model ancestor. Parenting it under HumanoidRootPart made every hit
	-- resolve to nil and left dummies silently immortal (playtest round 5).
	humanoid.Parent = model

	-- Floating health bar (green -> red) above the head.
	local barLow = Color3.fromRGB(220, 60, 60)
	local barHigh = Color3.fromRGB(70, 220, 110)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "HealthBar"
	billboard.Size = UDim2.new(4, 0, 0.55, 0)
	billboard.StudsOffset = Vector3.new(0, 3.4, 0)
	billboard.Adornee = root
	billboard.MaxDistance = 250
	billboard.Parent = root

	local background = Instance.new("Frame")
	background.Name = "Background"
	background.Size = UDim2.fromScale(1, 1)
	background.BackgroundColor3 = Color3.fromRGB(20, 24, 30)
	background.BackgroundTransparency = 0.2
	background.BorderSizePixel = 0
	background.Parent = billboard

	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.Size = UDim2.fromScale(1, 1)
	bar.BorderSizePixel = 0
	bar.BackgroundColor3 = barHigh
	bar.Parent = background

	local function updateBar()
		local f = math.clamp(humanoid.Health / humanoid.MaxHealth, 0, 1)
		bar.Size = UDim2.fromScale(f, 1)
		bar.BackgroundColor3 = barLow:Lerp(barHigh, f)
	end
	humanoid.HealthChanged:Connect(updateBar)
	updateBar()

	humanoid.Died:Connect(function()
		task.wait(RESPAWN_SECONDS)
		if model.Parent then
			humanoid.Health = humanoid.MaxHealth
		end
	end)

	model.Parent = parent
	return model
end

local folder = Instance.new("Folder")
folder.Name = "TestDummies"
folder.Parent = Workspace

for i, base in ipairs(DUMMY_POSITIONS) do
	spawnDummy(i, base, folder)
end
