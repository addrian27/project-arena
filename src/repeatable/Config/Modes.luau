--!strict
-- Game-mode rules. Pure data, headless-testable. The server reads these to
-- run match state machines; the client reads them for HUD/scoreboard labels.

export type ModeId = "Duel" | "TeamDuel" | "FreeForAll"

export type ModeRules = {
	id: ModeId,
	displayName: string,
	-- Round-based modes (Duel, Team Duel):
	roundsToWin: number?,
	teamSize: number?, -- players per side; > 1 makes rounds team-wipe based
	-- Timer-based modes (Free For All):
	roundSeconds: number?,
	pointsToWin: number?,
	pointsPerKill: number?,
	-- Common:
	maxPlayers: number,
	allowsMidJoin: boolean,
}

local Modes = {}

Modes.All = {
	Duel = {
		id = "Duel",
		displayName = "Duel",
		roundsToWin = 5,
		teamSize = 1,
		maxPlayers = 2,
		allowsMidJoin = false,
	},
	TeamDuel = {
		id = "TeamDuel",
		displayName = "Team Duel",
		roundsToWin = 5,
		teamSize = 5,
		maxPlayers = 10,
		allowsMidJoin = false,
	},
	FreeForAll = {
		id = "FreeForAll",
		displayName = "Free For All",
		roundSeconds = 480,
		pointsToWin = 250,
		pointsPerKill = 2,
		maxPlayers = 16,
		allowsMidJoin = true,
	},
} :: { [ModeId]: ModeRules }

function Modes.isValid(id: string): boolean
	return Modes.All[id :: ModeId] ~= nil
end

return Modes
