--!strict
-- Phase 3a results screen: renders the server's MatchResults packet
-- (scoreboard + idempotent rewards) when a match ends, and hides itself when
-- the next match reaches Lobby/Countdown. Pure presentation — the client
-- only renders server truth (GAME_PLAN §8).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Contract = require(ReplicatedStorage:WaitForChild("Net"):WaitForChild("Contract"))

local ResultsScreen = {}

local PANEL_WIDTH = 620
local PANEL_HEIGHT = 470
local ROW_HEIGHT = 26

function ResultsScreen.start()
	local localPlayer = Players.LocalPlayer
	local playerGui = localPlayer:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "ResultsScreen"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 20 -- above MatchHud (5)
	gui.Enabled = false
	gui.Parent = playerGui

	local dim = Instance.new("Frame")
	dim.Name = "Dim"
	dim.Size = UDim2.new(1, 0, 1, 0)
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 0.45
	dim.BorderSizePixel = 0
	dim.Parent = gui

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.new(0.5, 0, 0.5, 0)
	panel.Size = UDim2.new(0, PANEL_WIDTH, 0, PANEL_HEIGHT)
	panel.BackgroundColor3 = Color3.fromRGB(22, 24, 30)
	panel.BorderSizePixel = 0
	panel.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = panel

	local function makeLabel(name: string, y: number, height: number, textSize: number, color: Color3): TextLabel
		local label = Instance.new("TextLabel")
		label.Name = name
		label.Position = UDim2.new(0, 0, 0, y)
		label.Size = UDim2.new(1, 0, 0, height)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBold
		label.TextScaled = true
		label.TextSize = textSize
		label.TextColor3 = color
		label.Text = ""
		label.Parent = panel
		return label
	end

	local title = makeLabel("Title", 14, 26, 20, Color3.fromRGB(170, 176, 195))
	title.Text = "MATCH RESULTS"

	local outcome = makeLabel("Outcome", 44, 46, 34, Color3.fromRGB(235, 235, 235))

	local winnerLine = makeLabel("WinnerLine", 94, 22, 15, Color3.fromRGB(150, 155, 170))

	local rowsFrame = Instance.new("ScrollingFrame")
	rowsFrame.Name = "Rows"
	rowsFrame.Position = UDim2.new(0, 20, 0, 122)
	rowsFrame.Size = UDim2.new(1, -40, 1, -(122 + 92))
	rowsFrame.BackgroundTransparency = 1
	rowsFrame.BorderSizePixel = 0
	rowsFrame.ScrollBarThickness = 6
	rowsFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	rowsFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
	rowsFrame.Parent = panel

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Padding = UDim.new(0, 2)
	rowLayout.Parent = rowsFrame

	local rewardsLabel = makeLabel("Rewards", 0, 34, 18, Color3.fromRGB(255, 205, 90))
	rewardsLabel.Position = UDim2.new(0, 20, 1, -86)
	rewardsLabel.Size = UDim2.new(1, -40, 0, 34)
	rewardsLabel.Visible = false

	local hint = makeLabel("Hint", 0, 22, 13, Color3.fromRGB(130, 135, 150))
	hint.Position = UDim2.new(0, 0, 1, -40)
	hint.Text = "Next match starting..."

	local function clearRows()
		for _, child in ipairs(rowsFrame:GetChildren()) do
			if child:IsA("TextLabel") then
				child:Destroy()
			end
		end
	end

	local function addRow(order: number, text: string, color: Color3)
		local row = Instance.new("TextLabel")
		row.Name = "Row" .. order
		row.LayoutOrder = order
		row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
		row.BackgroundTransparency = 1
		row.Font = Enum.Font.Gotham
		row.TextScaled = true
		row.TextSize = 14
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.TextColor3 = color
		row.Text = text
		row.Parent = rowsFrame
	end

	local function render(payload: any)
		clearRows()

		local rows: { any } = {}
		for _, row in ipairs(payload.players or {}) do
			table.insert(rows, row)
		end
		table.sort(rows, function(a: any, b: any): boolean
			if a.score ~= b.score then
				return a.score > b.score
			end
			return a.kills > b.kills
		end)

		local myRow: any = nil
		for _, row in ipairs(rows) do
			if row.name == localPlayer.Name then
				myRow = row
				break
			end
		end

		if myRow ~= nil and myRow.won == true then
			outcome.Text = "VICTORY"
			outcome.TextColor3 = Color3.fromRGB(120, 255, 130)
		elseif myRow ~= nil and myRow.won == false then
			outcome.Text = "DEFEAT"
			outcome.TextColor3 = Color3.fromRGB(255, 110, 110)
		else
			outcome.Text = "DRAW"
			outcome.TextColor3 = Color3.fromRGB(235, 235, 235)
		end

		if payload.winnerName ~= nil then
			winnerLine.Text = tostring(payload.winnerName) .. " WINS THE MATCH"
		else
			winnerLine.Text = "NO WINNER"
		end

		for order, row in ipairs(rows) do
			local isYou = row.name == localPlayer.Name
			local tag = ""
			if isYou then
				tag = "  (YOU)"
			elseif payload.winnerName ~= nil and row.name == payload.winnerName then
				tag = "  (WINNER)"
			end
			local color = if isYou then Color3.fromRGB(130, 255, 140) else Color3.fromRGB(225, 228, 235)
			addRow(
				order,
				string.format(
					"%d.  %s%s   |   %s pts   |   %d kills",
					order,
					tostring(row.name),
					tag,
					tostring(row.score),
					tonumber(row.kills) or 0
				),
				color
			)
		end

		if myRow ~= nil and myRow.rewards ~= nil then
			local rewards = myRow.rewards
			if rewards.alreadyProcessed then
				rewardsLabel.Text = "Rewards already granted for this match"
			else
				local parts = {
					string.format("+%d KEYS", rewards.keysEarned),
					string.format("+%d XP", rewards.xpEarned),
				}
				if rewards.firstWin then
					table.insert(parts, "FIRST WIN OF THE DAY")
				end
				if rewards.levelsGained > 0 then
					table.insert(parts, "LEVEL UP - " .. tostring(rewards.newLevel))
				end
				rewardsLabel.Text = table.concat(parts, "    ")
			end
			rewardsLabel.Visible = true
		else
			rewardsLabel.Visible = false
		end

		gui.Enabled = true
	end

	ReplicatedStorage:WaitForChild("ResultsRemotes")
		:WaitForChild(Contract.RemoteEvents.MatchResults).OnClientEvent
		:Connect(function(payload: any)
			render(payload)
		end)

	-- Hide as soon as the next match starts looping back to Lobby/Countdown.
	ReplicatedStorage:WaitForChild("MatchRemotes")
		:WaitForChild(Contract.RemoteEvents.MatchUpdate).OnClientEvent
		:Connect(function(state: any)
			if state.phase == "Lobby" or state.phase == "Countdown" then
				gui.Enabled = false
			end
		end)
end

return ResultsScreen
