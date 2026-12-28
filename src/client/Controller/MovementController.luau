--!strict
-- Phase 1 movement controller: walk/sprint/slide/slide-hop on top of Humanoid.
-- Pure timing logic lives in repeatable/Config/Movement (headless-tested);
-- this module applies it to the Roblox character.
-- Input: keyboard/mouse for now; touch/gamepad are TODO (Phase 2 polish).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Movement = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Movement"))

local MovementController = {}

local player = Players.LocalPlayer

local input = {
	sprintHeld = false,
	slideQueued = false,
}

local state: string = "Walk"
local slideStartedAt: number = -1
local slideCooldownUntil: number = 0

local function getHumanoid(): Humanoid?
	local character = player.Character
	if not character then
		return nil
	end
	return character:FindFirstChildOfClass("Humanoid")
end

local function resetState()
	state = "Walk"
	slideStartedAt = -1
	slideCooldownUntil = 0
	input.sprintHeld = false
	input.slideQueued = false
end

local function startSlide(humanoid: Humanoid)
	state = "Slide"
	slideStartedAt = os.clock()
	humanoid.WalkSpeed = Movement.SlideSpeed
end

local function finishSlide(humanoid: Humanoid)
	slideCooldownUntil = os.clock() + Movement.SlideCooldown
	slideStartedAt = -1
	if state == "Slide" then
		state = "Walk"
		humanoid.WalkSpeed = Movement.WalkSpeed
	end
end

-- Slide-hop: jumping inside the window right after starting a slide keeps the
-- slide speed and adds a forward boost. The native control script still
-- performs the jump itself; we only add momentum on top.
local function trySlideHop()
	if state ~= "Slide" then
		return
	end
	local character = player.Character
	local humanoid = getHumanoid()
	local camera = workspace.CurrentCamera
	if not character or not humanoid or not camera then
		return
	end
	if not Movement.isSlideHop(os.clock() - slideStartedAt) then
		return
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local rootPart = root :: BasePart
	local velocity = rootPart.AssemblyLinearVelocity
	local look = camera.CFrame.lookVector
	local targetSpeed = Movement.SlideSpeed * 1.3
	local boost = Vector3.new(look.X * targetSpeed - velocity.X, 18, look.Z * targetSpeed - velocity.Z)

	local existing = rootPart:FindFirstChild("SlideHopImpulse")
	local linearVelocity: LinearVelocity
	if existing and existing:IsA("LinearVelocity") then
		linearVelocity = existing :: LinearVelocity
	else
		linearVelocity = Instance.new("LinearVelocity")
		linearVelocity.Name = "SlideHopImpulse"
		linearVelocity.MaxForce = 0 -- impulse-only: no continuous force
		linearVelocity.VectorVelocity = Vector3.zero
		linearVelocity.Parent = rootPart
	end
	linearVelocity:ApplyImpulse(boost)

	state = "Air"
	slideStartedAt = -1
	slideCooldownUntil = os.clock() + Movement.SlideCooldown
end

function MovementController.start()
	UserInputService.InputBegan:Connect(function(inputObject: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end
		local code = inputObject.KeyCode
		if code == Enum.KeyCode.LeftShift or code == Enum.KeyCode.RightShift then
			input.sprintHeld = true
		elseif code == Enum.KeyCode.C or code == Enum.KeyCode.LeftControl then
			input.slideQueued = true
		elseif code == Enum.KeyCode.Space then
			trySlideHop()
		end
	end)

	UserInputService.InputEnded:Connect(function(inputObject: InputObject, _gameProcessed: boolean)
		if inputObject.KeyCode == Enum.KeyCode.LeftShift or inputObject.KeyCode == Enum.KeyCode.RightShift then
			input.sprintHeld = false
		end
	end)

	player.CharacterAdded:Connect(function(_character: Model)
		resetState()
	end)

	RunService.Heartbeat:Connect(function(_dt: number)
		local humanoid = getHumanoid()
		if not humanoid then
			return
		end
		local now = os.clock()

		if state == "Slide" then
			if now - slideStartedAt >= Movement.SlideDuration then
				finishSlide(humanoid)
			end
			return
		end

		if input.slideQueued then
			input.slideQueued = false
			if humanoid.FloorMaterial ~= Enum.Material.Air and now >= slideCooldownUntil then
				startSlide(humanoid)
				return
			end
		end

		-- Walk/sprint speed selection (sprint only while actually moving).
		local moving = humanoid.MoveDirection.Magnitude > 0.1
		if input.sprintHeld and moving then
			state = "Sprint"
			humanoid.WalkSpeed = Movement.SprintSpeed
		else
			state = "Walk"
			humanoid.WalkSpeed = Movement.WalkSpeed
		end
	end)
end

return MovementController
