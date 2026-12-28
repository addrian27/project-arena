--!strict
-- Phase 3b queue panel: the client side of matchmaking. Two queue buttons
-- (Duel 1v1, Team Duel 5v5), a live status line (wait time, queue size,
-- validation errors from the server) and a match-found notice. Pure
-- presentation — the server owns all queue truth (GAME_PLAN §8).
--
-- Teleport is not wired yet (place IDs pending): when a match forms the
-- panel shows the found notice for a few seconds and returns to idle, since
-- the players were already removed from the queue server-side.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Contract = require(ReplicatedStorage:WaitForChild("Net"):WaitForChild("Contract"))
local Modes = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("Modes"))

local QueuePanel = {}

local PANEL_WIDTH = 250
local PANEL_HEIGHT = 178
local PAD = 14
local BUTTON_HEIGHT = 34
local FOUND_DISPLAY_SECONDS = 6

local QUEUED_MODES = { "Duel", "TeamDuel" }

local IDLE_COLOR = Color3.fromRGB(150, 155, 170)
local ACTIVE_COLOR = Color3.fromRGB(225, 228, 235)
local ERROR_COLOR = Color3.fromRGB(255, 120, 120)
local FOUND_COLOR = Color3.fromRGB(120, 255, 130)
local BUTTON_COLOR = Color3.fromRGB(40, 44, 54)
local BUTTON_HOVER_COLOR = Color3.fromRGB(56, 62, 76)

local function formatWait(seconds: number): string
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function displayNameFor(modeId: string): string
	local rules = Modes.All[modeId :: Modes.ModeId]
	return rules and rules.displayName or modeId
end

function QueuePanel.start()
	local localPlayer = Players.LocalPlayer
	local playerGui = localPlayer:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "QueuePanel"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10 -- above MatchHud (5), below ResultsScreen (20)
	gui.Parent = playerGui

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0, 1)
	panel.Position = UDim2.new(0, 16, 1, -16)
	panel.Size = UDim2.new(0, PANEL_WIDTH, 0, PANEL_HEIGHT)
	panel.BackgroundColor3 = Color3.fromRGB(22, 24, 30)
	panel.BorderSizePixel = 0
	panel.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = panel

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Position = UDim2.new(0, PAD, 0, 10)
	title.Size = UDim2.new(1, -PAD * 2, 0, 20)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextScaled = true
	title.TextColor3 = IDLE_COLOR
	title.Text = "MATCHMAKING"
	title.Parent = panel

	local buttons: { [string]: TextButton } = {}
	for index, modeId in ipairs(QUEUED_MODES) do
		local button = Instance.new("TextButton")
		button.Name = modeId .. "Button"
		button.Position = UDim2.new(0, PAD, 0, 38 + (index - 1) * (BUTTON_HEIGHT + 6))
		button.Size = UDim2.new(1, -PAD * 2, 0, BUTTON_HEIGHT)
		button.BackgroundColor3 = BUTTON_COLOR
		button.BorderSizePixel = 0
		button.AutoButtonColor = true
		button.Font = Enum.Font.GothamBold
		button.TextScaled = true
		button.TextColor3 = ACTIVE_COLOR
		button.Text = "Queue " .. displayNameFor(modeId)
		button.Parent = panel

		local buttonCorner = Instance.new("UICorner")
		buttonCorner.CornerRadius = UDim.new(0, 8)
		buttonCorner.Parent = button

		buttons[modeId] = button
	end

	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.Position = UDim2.new(0, PAD, 0, 38 + #QUEUED_MODES * (BUTTON_HEIGHT + 6) + 2)
	status.Size = UDim2.new(1, -PAD * 2, 1, -(38 + #QUEUED_MODES * (BUTTON_HEIGHT + 6) + 12))
	status.BackgroundTransparency = 1
	status.Font = Enum.Font.Gotham
	status.TextScaled = true
	status.TextSize = 14
	status.TextWrapped = true
	status.TextYAlignment = Enum.TextYAlignment.Top
	status.TextColor3 = IDLE_COLOR
	status.Text = "Select a mode to queue"
	status.Parent = panel

	-- Client-side mirror of the server's queue state, refreshed by
	-- QueueUpdate (every second while queued) and QueuedForMatch.
	local queuedMode: string? = nil
	local waitSeconds = 0
	local queueSize = 0
	local errorMessage: string? = nil
	local foundMode: string? = nil
	local foundText: string? = nil

	local function render()
		if foundMode then
			title.Text = "MATCH FOUND"
			title.TextColor3 = FOUND_COLOR
			status.Text = displayNameFor(foundMode :: string) .. "\n" .. (foundText or "")
			status.TextColor3 = FOUND_COLOR
		elseif queuedMode then
			title.Text = "IN QUEUE"
			title.TextColor3 = ACTIVE_COLOR
			status.Text = string.format(
				"Searching for %s...\n%s elapsed  -  %d in queue",
				displayNameFor(queuedMode :: string),
				formatWait(waitSeconds),
				queueSize
			)
			status.TextColor3 = ACTIVE_COLOR
		else
			title.Text = "MATCHMAKING"
			title.TextColor3 = IDLE_COLOR
			if errorMessage then
				status.Text = errorMessage :: string
				status.TextColor3 = ERROR_COLOR
			else
				status.Text = "Select a mode to queue"
				status.TextColor3 = IDLE_COLOR
			end
		end

		for modeId, button in pairs(buttons) do
			local isActive = queuedMode == modeId
			button.Active = foundMode == nil and (queuedMode == nil or isActive)
			if isActive then
				button.Text = "Leave " .. displayNameFor(modeId)
				button.BackgroundColor3 = BUTTON_HOVER_COLOR
			else
				button.Text = "Queue " .. displayNameFor(modeId)
				button.BackgroundColor3 = BUTTON_COLOR
			end
		end
	end

	local queueRemotes = ReplicatedStorage:WaitForChild("QueueRemotes")
	local joinRemote = queueRemotes:WaitForChild(Contract.RemoteEvents.QueueJoin)
	local leaveRemote = queueRemotes:WaitForChild(Contract.RemoteEvents.QueueLeave)
	local updateRemote = queueRemotes:WaitForChild(Contract.RemoteEvents.QueueUpdate)
	local foundRemote = queueRemotes:WaitForChild(Contract.RemoteEvents.QueuedForMatch)

	for modeId, button in pairs(buttons) do
		button.MouseButton1Click:Connect(function()
			if foundMode then
				return
			end
			if queuedMode == modeId then
				leaveRemote:FireServer()
			else
				joinRemote:FireServer(modeId)
			end
		end)
	end

	-- NOTE: the found state is deliberately NOT cleared here. The server
	-- fires QueuedForMatch and immediately QueueUpdate(queued=false); the
	-- found notice owns itself until its display timer expires.
	updateRemote.OnClientEvent:Connect(function(payload: any)
		local data = payload :: { [string]: any }
		if data.queued == true then
			queuedMode = data.mode :: string?
			waitSeconds = tonumber(data.waitSeconds) or 0
			queueSize = tonumber(data.queueSize) or 0
			errorMessage = nil
		else
			queuedMode = nil
			waitSeconds = 0
			queueSize = 0
			errorMessage = data.error :: string?
		end
		render()
	end)

	foundRemote.OnClientEvent:Connect(function(payload: any)
		local data = payload :: { [string]: any }
		local mode = data.mode :: string?
		if mode == nil then
			return
		end

		local teams = data.teams :: { [string]: any }
		local function teamNames(team: any): string
			local names: { string } = {}
			for _, row in ipairs(team or {}) do
				local entry = row :: { [string]: any }
				table.insert(names, tostring(entry.name))
			end
			return table.concat(names, ", ")
		end

		foundMode = mode
		foundText = teamNames(teams and teams.teamA) .. "  vs  " .. teamNames(teams and teams.teamB)
		render()

		-- The server already removed everyone from the queue; after the
		-- notice fades the panel returns to idle (teleport lands with the
		-- hub phase and will take over from here).
		task.delay(FOUND_DISPLAY_SECONDS, function()
			foundMode = nil
			foundText = nil
			render()
		end)
	end)

	render()
end

return QueuePanel
