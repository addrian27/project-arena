--!strict
-- Phase 2 match HUD: top-center phase/timer/score board + top-right killfeed.
-- Pure presentation: every value comes from the server's MatchUpdate
-- snapshots and KillFeed lines (GAME_PLAN §8: the client never simulates
-- match state, it only renders it).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Contract = require(ReplicatedStorage:WaitForChild("Net"):WaitForChild("Contract"))

local KILLFEED_MAX_LINES = 5
local KILLFEED_LINE_SECONDS = 5

local MatchHud = {}

-- Formatting helpers ---------------------------------------------------------

local function formatClock(seconds: number): string
	seconds = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

-- Side key ("p" .. userId, see MatchService) -> display name. Players who
-- left fall back to their id so the board never shows blanks.
local function sideDisplayName(sideKey: string): string
	if sideKey:sub(1, 1) == "p" then
		local userId = tonumber(sideKey:sub(2))
		if userId ~= nil then
			local player = Players:GetPlayerByUserId(userId)
			if player then
				return player.Name
			end
			return "Player " .. userId
		end
	end
	return sideKey
end

local function bestOf(scores: { [string]: number }): (string?, number)
	local bestKey: string? = nil
	local bestValue = -1
	for key, value in scores do
		if value > bestValue then
			bestKey = key
			bestValue = value
		end
	end
	return bestKey, bestValue
end

-- Entry point ----------------------------------------------------------------

function MatchHud.start()
	local localPlayer = Players.LocalPlayer
	local playerGui = localPlayer:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "MatchHud"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	gui.Parent = playerGui

	local title = Instance.new("TextLabel")
	title.Name = "PhaseTitle"
	title.AnchorPoint = Vector2.new(0.5, 0)
	title.Position = UDim2.new(0.5, 0, 0, 24)
	title.Size = UDim2.new(0, 640, 0, 40)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextScaled = true
	title.TextColor3 = Color3.new(1, 1, 1)
	title.TextStrokeColor3 = Color3.new(0, 0, 0)
	title.TextStrokeTransparency = 0.4
	title.Text = "WAITING FOR PLAYERS"
	title.Parent = gui

	local sub = Instance.new("TextLabel")
	sub.Name = "PhaseDetail"
	sub.AnchorPoint = Vector2.new(0.5, 0)
	sub.Position = UDim2.new(0.5, 0, 0, 66)
	sub.Size = UDim2.new(0, 640, 0, 26)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.Gotham
	sub.TextScaled = true
	sub.TextColor3 = Color3.new(1, 1, 1)
	sub.TextStrokeColor3 = Color3.new(0, 0, 0)
	sub.TextStrokeTransparency = 0.4
	sub.Text = ""
	sub.Parent = gui

	local feed = Instance.new("Frame")
	feed.Name = "KillFeed"
	feed.AnchorPoint = Vector2.new(1, 0)
	feed.Position = UDim2.new(1, -16, 0, 16)
	feed.Size = UDim2.new(0, 380, 0, 0)
	feed.AutomaticSize = Enum.AutomaticSize.Y
	feed.BackgroundTransparency = 1
	feed.Parent = gui

	local feedLayout = Instance.new("UIListLayout")
	feedLayout.SortOrder = Enum.SortOrder.LayoutOrder
	feedLayout.Padding = UDim.new(0, 2)
	feedLayout.Parent = feed

	local lines: { TextLabel } = {}
	local nextFeedOrder = 0

	local function addKillLine(payload: any)
		local killer = tostring(payload.killer)
		local victim = tostring(payload.victim)
		local weapon = tostring(payload.weapon)

		local line = Instance.new("TextLabel")
		line.Name = "KillLine"
		line.Size = UDim2.new(1, 0, 0, 22)
		line.BackgroundTransparency = 1
		line.Font = Enum.Font.GothamBold
		line.TextScaled = true
		line.TextColor3 = if killer == localPlayer.Name then Color3.fromRGB(130, 255, 130) else Color3.new(1, 1, 1)
		line.TextStrokeColor3 = Color3.new(0, 0, 0)
		line.TextStrokeTransparency = 0.4
		line.Text = string.format("%s  ▸  %s  [%s]", killer, victim, weapon)
		nextFeedOrder += 1
		line.LayoutOrder = nextFeedOrder
		line.Parent = feed

		table.insert(lines, line)
		while #lines > KILLFEED_MAX_LINES do
			table.remove(lines, 1):Destroy()
		end

		task.delay(KILLFEED_LINE_SECONDS, function()
			for index, existing in ipairs(lines) do
				if existing == line then
					table.remove(lines, index)
					break
				end
			end
			if line.Parent then
				line:Destroy()
			end
		end)
	end

	-- Score detail line under the phase title. Continuous modes (currently
	-- only Free For All in Phase 2b) show points; round-based modes show
	-- round wins.
	local function scoreDetail(state: any): string
		local myKey = "p" .. localPlayer.UserId
		local rules = state.rules
		if rules.pointsToWin and rules.pointsToWin > 0 then
			local mine: number = state.points[myKey] or 0
			local leaderKey, leaderValue = bestOf(state.points)
			if leaderKey ~= nil and leaderKey ~= myKey then
				return string.format(
					"YOU %d   |   LEADER %s: %d   |   FIRST TO %d",
					mine,
					sideDisplayName(leaderKey),
					leaderValue,
					rules.pointsToWin
				)
			end
			return string.format("YOU %d   |   FIRST TO %d POINTS", mine, rules.pointsToWin)
		end
		local myWins: number = state.roundWins[myKey] or 0
		local leaderKey, leaderWins = bestOf(state.roundWins)
		if leaderKey ~= nil and leaderKey ~= myKey then
			return string.format(
				"ROUNDS   YOU %d   |   %s: %d   |   FIRST TO %d",
				myWins,
				sideDisplayName(leaderKey),
				leaderWins,
				rules.roundsToWin
			)
		end
		return string.format("ROUNDS   FIRST TO %d", rules.roundsToWin)
	end

	local function renderState(state: any)
		local phase = state.phase
		local rules = state.rules

		if phase == "Lobby" then
			title.Text = "WAITING FOR PLAYERS"
			sub.Text = "The match starts automatically when someone joins"
		elseif phase == "Countdown" then
			title.Text = "MATCH STARTS IN " .. tostring(math.ceil(state.phaseTimeLeft))
			sub.Text = ""
		elseif phase == "RoundActive" then
			if rules.pointsToWin and rules.pointsToWin > 0 then
				title.Text = "FREE FOR ALL"
			else
				title.Text = "ROUND " .. tostring(state.roundNumber)
			end
			sub.Text = formatClock(state.phaseTimeLeft) .. "   |   " .. scoreDetail(state)
		elseif phase == "RoundEnd" then
			if state.winner then
				title.Text = sideDisplayName(state.winner) .. " WINS ROUND " .. tostring(state.roundNumber)
			else
				title.Text = "ROUND " .. tostring(state.roundNumber) .. " - DRAW"
			end
			sub.Text = "Next round in " .. tostring(math.ceil(state.phaseTimeLeft)) .. "s"
		else -- MatchEnd
			if state.winner then
				title.Text = sideDisplayName(state.winner) .. " WINS THE MATCH"
			else
				title.Text = "MATCH OVER - DRAW"
			end
			sub.Text = "New match starting..."
		end
	end

	local remotes = ReplicatedStorage:WaitForChild("MatchRemotes")
	remotes:WaitForChild(Contract.RemoteEvents.MatchUpdate).OnClientEvent:Connect(renderState)
	remotes:WaitForChild(Contract.RemoteEvents.KillFeed).OnClientEvent:Connect(addKillLine)
end

return MatchHud
