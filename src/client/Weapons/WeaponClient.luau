--!strict
-- Phase 1 client weapon layer: fire input, fire-rate gating, viewmodel
-- placeholder (recoil kick), tracers, hitmarker, and a minimal ammo readout.
-- The server is authoritative: every shot is a ShotReport; the server decides
-- hits and replies with HitConfirmed. Client-side gating is cosmetic only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")

local Contract = require(ReplicatedStorage:WaitForChild("Net"):WaitForChild("Contract"))
local Weapons = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Weapons"))

local WeaponClient = {}

local player = Players.LocalPlayer

-- Prototype loadout: one primary until the loadout UI lands (Phase 2).
local currentWeapon = Weapons.ByID["ar_karma"]

-- Firing state (client-side prediction; the server validates everything).
local firing = false
local nextShotAt = 0
local ammoLeft = currentWeapon.magSize

-- Recoil state (viewmodel kick + a small camera bump via Humanoid.CameraOffset).
local recoilPitch = 0

-- Sounds: TODO source real SFX (Creator Store / uploaded assets) in Phase 2.
-- The wiring lives here; empty sound ids keep everything silent for now.

local shotReportRemote: RemoteEvent
local hitConfirmedRemote: RemoteEvent

local hudGui: ScreenGui?
local ammoLabel: TextLabel?
local hitmarkerLabel: TextLabel?

local function ensureRemotes()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	shotReportRemote = remotes:WaitForChild(Contract.RemoteEvents.ShotReport) :: RemoteEvent
	hitConfirmedRemote = remotes:WaitForChild(Contract.RemoteEvents.HitConfirmed) :: RemoteEvent
end

local function getMuzzlePosition(): Vector3
	-- Placeholder muzzle: slightly right/below/forward of the camera.
	local camera = workspace.CurrentCamera
	if not camera then
		return Vector3.zero
	end
	-- .Position: CFrame * CFrame yields a CFrame, but callers need a Vector3.
	return (camera.CFrame * CFrame.new(0.5, -0.4, -2)).Position
end

local function spawnTracer(from: Vector3, to: Vector3)
	local distance = (to - from).Magnitude
	if distance <= 0 then
		return
	end
	local tracer = Instance.new("Part")
	tracer.Anchored = true
	tracer.CanCollide = false
	tracer.CanQuery = false
	tracer.CanTouch = false
	tracer.Material = Enum.Material.Neon
	tracer.Color = Color3.fromRGB(255, 220, 120)
	tracer.Size = Vector3.new(0.08, 0.08, distance)
	tracer.CFrame = CFrame.lookAt((from + to) / 2, to)
	tracer.Parent = workspace
	Debris:AddItem(tracer, 0.08)
end

local function spawnMuzzleFlash()
	local flash = Instance.new("Part")
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	flash.Material = Enum.Material.Neon
	flash.Color = Color3.fromRGB(255, 240, 180)
	flash.Size = Vector3.new(0.35, 0.35, 0.35)
	flash.CFrame = CFrame.new(getMuzzlePosition())
	flash.Parent = workspace
	Debris:AddItem(flash, 0.05)
end

local function kickRecoil()
	-- Viewmodel-style recoil: pitch up per shot, recover over time.
	recoilPitch += 0.9 -- degrees
end

local function updateRecoil(dt: number)
	if recoilPitch > 0 then
		recoilPitch = math.max(0, recoilPitch - 14 * dt)
	end
	-- Small camera bump while recoiling (safe: Humanoid.CameraOffset, not a
	-- CFrame overwrite that would fight the camera script).
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.CameraOffset = Vector3.new(0, recoilPitch * 0.004, 0)
	end
end

local BUILD_TAG = "BUILD v10 - 2026-12-28"

local function ensureHud()
	if hudGui then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "Phase1Hud"
	gui.ResetOnSpawn = false

	-- Crosshair: persistent center reference. First person hides the body
	-- (CameraController), which otherwise leaves nothing to aim with.
	local crosshair = Instance.new("TextLabel")
	crosshair.Name = "Crosshair"
	crosshair.Size = UDim2.new(0, 26, 0, 26)
	crosshair.Position = UDim2.new(0.5, -13, 0.5, -13)
	crosshair.BackgroundTransparency = 1
	crosshair.TextColor3 = Color3.new(1, 1, 1)
	crosshair.TextTransparency = 0.35
	crosshair.TextScaled = true
	crosshair.Text = "+"
	crosshair.Font = Enum.Font.GothamBold
	crosshair.Parent = gui

	local hitmarker = Instance.new("TextLabel")
	hitmarker.Name = "Hitmarker"
	hitmarker.Size = UDim2.new(0, 48, 0, 48)
	hitmarker.Position = UDim2.new(0.5, -24, 0.5, -24)
	hitmarker.BackgroundTransparency = 1
	hitmarker.TextColor3 = Color3.new(1, 1, 1)
	hitmarker.TextTransparency = 1
	hitmarker.TextScaled = true
	hitmarker.Text = "+"
	hitmarker.Font = Enum.Font.GothamBold
	hitmarker.Parent = gui

	local ammo = Instance.new("TextLabel")
	ammo.Name = "Ammo"
	ammo.Size = UDim2.new(0, 160, 0, 40)
	ammo.Position = UDim2.new(1, -180, 1, -60)
	ammo.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
	ammo.BackgroundTransparency = 0.5
	ammo.TextColor3 = Color3.new(1, 1, 1)
	ammo.TextScaled = true
	ammo.Text = ("%d / %d"):format(ammoLeft, currentWeapon.magSize)
	ammo.Font = Enum.Font.GothamBold
	ammo.Parent = gui

	-- Build tag: always-visible corner label so playtests can confirm which
	-- build is running without hunting for the world sign.
	local buildTag = Instance.new("TextLabel")
	buildTag.Name = "BuildTag"
	buildTag.Size = UDim2.new(0, 250, 0, 22)
	buildTag.Position = UDim2.new(0, 10, 0, 8)
	buildTag.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
	buildTag.BackgroundTransparency = 0.5
	buildTag.TextColor3 = Color3.fromRGB(120, 220, 255)
	buildTag.TextScaled = true
	buildTag.Text = BUILD_TAG
	buildTag.Font = Enum.Font.GothamBold
	buildTag.Parent = gui

	gui.Parent = player:WaitForChild("PlayerGui")
	hudGui = gui
	hitmarkerLabel = hitmarker
	ammoLabel = ammo
end

local function refreshAmmoLabel()
	if ammoLabel and ammoLabel.Parent then
		ammoLabel.Text = ("%d / %d"):format(ammoLeft, currentWeapon.magSize)
	end
end

local function flashHitmarker(isKill: boolean)
	if not hitmarkerLabel or not hitmarkerLabel.Parent then
		return
	end
	hitmarkerLabel.TextColor3 = if isKill then Color3.fromRGB(255, 80, 80) else Color3.new(1, 1, 1)
	hitmarkerLabel.TextTransparency = 0
	task.delay(0.12, function()
		if hitmarkerLabel and hitmarkerLabel.Parent then
			hitmarkerLabel.TextTransparency = 1
		end
	end)
end

local function tryFire()
	local now = os.clock()
	if now < nextShotAt then
		return
	end
	if ammoLeft <= 0 then
		-- The server auto-reloads on empty and tells us via HitConfirmed;
		-- just ignore trigger pulls until then.
		return
	end
	nextShotAt = now + 60 / currentWeapon.fireRateRpm
	ammoLeft -= 1

	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local originVec = camera.CFrame.Position
	local directionVec = camera.CFrame.lookVector
	shotReportRemote:FireServer({
		weaponId = currentWeapon.id,
		clientTime = now,
		origin = { x = originVec.X, y = originVec.Y, z = originVec.Z },
		direction = { x = directionVec.X, y = directionVec.Y, z = directionVec.Z },
	})

	spawnMuzzleFlash()
	kickRecoil()
	refreshAmmoLabel()
end

function WeaponClient.start()
	ensureRemotes()
	ensureHud()

	hitConfirmedRemote.OnClientEvent:Connect(function(payload: any)
		local p = payload :: { [string]: any }
		if p.shooterId ~= player.UserId then
			return -- Phase 1: only react to our own shots
		end
		if type(p.ammoLeft) == "number" then
			ammoLeft = p.ammoLeft
			refreshAmmoLabel()
		end
		-- Hitmarker first: a visual failure below must never swallow it.
		if p.hit then
			flashHitmarker(p.kill == true)
		end
		if type(p.endpoint) == "table" then
			local endpoint = p.endpoint :: { x: number, y: number, z: number }
			spawnTracer(getMuzzlePosition(), Vector3.new(endpoint.x, endpoint.y, endpoint.z))
		end
	end)

	UserInputService.InputBegan:Connect(function(inputObject: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end
		if inputObject.UserInputType == Enum.UserInputType.MouseButton1 then
			firing = true
			tryFire()
		end
	end)

	UserInputService.InputEnded:Connect(function(inputObject: InputObject, _gameProcessed: boolean)
		if inputObject.UserInputType == Enum.UserInputType.MouseButton1 then
			firing = false
		end
	end)

	-- Viewmodel placeholder: a simple box in front of the camera with a kick
	-- offset. TODO: replace with a real viewmodel rig in Phase 2.
	local viewmodel = Instance.new("Part")
	viewmodel.Name = "ViewmodelPlaceholder"
	viewmodel.Anchored = true
	viewmodel.CanCollide = false
	viewmodel.CanQuery = false
	viewmodel.CanTouch = false
	viewmodel.Color = Color3.fromRGB(40, 44, 52)
	viewmodel.Material = Enum.Material.SmoothPlastic
	viewmodel.Size = Vector3.new(0.25, 0.25, 1.4)
	viewmodel.Parent = workspace

	RunService.RenderStepped:Connect(function(dt: number)
		updateRecoil(dt)
		local camera = workspace.CurrentCamera
		if camera then
			viewmodel.CFrame = camera.CFrame
				* CFrame.new(0.55, -0.45, -1.1)
				* CFrame.Angles(math.rad(recoilPitch * 0.5), 0, 0)
				* CFrame.new(0, 0, recoilPitch * 0.01)
		end
		if firing then
			tryFire()
		end
	end)
end

return WeaponClient
