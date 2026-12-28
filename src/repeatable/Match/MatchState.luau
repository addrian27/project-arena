--!strict
-- Match flow core (Phase 2): pure state machine + scoring for Rivals-style
-- modes (GAME_PLAN.md §2.1, §6). No Roblox APIs, no clocks, no randomness:
-- MatchService on the server drives this with real time and players, and the
-- client may require the same module to project state for the HUD. Side keys
-- are opaque strings: player keys for Duel/FFA, team keys for Team Duel.
-- Design rule #1: the server owns match truth; clients only render it.

local MatchState = {}

export type MatchPhase = "Lobby" | "Countdown" | "RoundActive" | "RoundEnd" | "MatchEnd"

-- "RoundBased": first side to win `roundsToWin` rounds wins (Duel, Team Duel).
-- "Continuous": first side to reach `pointsToWin` points wins (Free For All);
-- the single timed round is the whole match.
export type MatchStyle = "RoundBased" | "Continuous"

export type MatchRules = {
	style: MatchStyle,
	roundsToWin: number,
	roundSeconds: number,
	countdownSeconds: number,
	roundEndSeconds: number,
	pointsToWin: number,
	pointsPerKill: number,
	-- RoundBased only: "FirstElimination" ends the round on any kill (Duel);
	-- "TeamWipe" ends it only when one side is fully eliminated (Team Duel).
	roundEndsOn: "FirstElimination" | "TeamWipe",
	-- RoundBased + TeamWipe: players per side; a side is wiped once it has
	-- taken this many deaths in the round.
	sideSize: number,
}

-- Flat record (not a union) so HUD/remote consumers can read fields without
-- narrowing; `kind` discriminates.
export type MatchEvent = {
	kind: "CountdownStarted" | "RoundStarted" | "RoundEnded" | "MatchEnded",
	roundNumber: number?,
	winner: string?,
	reason: ("Elimination" | "Time")?,
}

export type MatchState = {
	rules: MatchRules,
	phase: MatchPhase,
	roundNumber: number,
	phaseTimeLeft: number,
	roundWins: { [string]: number },
	points: { [string]: number },
	-- Deaths taken this round per side key; TeamWipe rounds only, reset at
	-- every RoundStarted. Empty in other modes.
	roundDeaths: { [string]: number },
	winner: string?,
}

-- Structurally compatible with Config/Modes.ModeRules. MatchState deliberately
-- does NOT require Modes so it stays dependency-free in every environment;
-- the server maps Modes rows through rulesFromMode.
export type ModeLike = {
	roundsToWin: number?,
	roundSeconds: number?,
	pointsToWin: number?,
	pointsPerKill: number?,
	teamSize: number?,
}

local DEFAULT_COUNTDOWN_SECONDS = 3
local DEFAULT_ROUND_END_SECONDS = 4
local DUEL_ROUND_SECONDS = 90 -- GAME_PLAN.md §7: 90-second rounds
local FFA_ROUND_SECONDS = 480 -- Fallback when a mode row omits roundSeconds

local function copyScores(scores: { [string]: number }): { [string]: number }
	local out: { [string]: number } = {}
	for key, value in scores do
		out[key] = value
	end
	return out
end

local function clone(state: MatchState): MatchState
	return {
		rules = state.rules,
		phase = state.phase,
		roundNumber = state.roundNumber,
		phaseTimeLeft = state.phaseTimeLeft,
		roundWins = copyScores(state.roundWins),
		points = copyScores(state.points),
		roundDeaths = copyScores(state.roundDeaths),
		winner = state.winner,
	}
end

-- Highest scorer, or nil when the top is tied or empty.
local function topScorer(points: { [string]: number }): string?
	local best: string? = nil
	local bestValue = -1
	local tied = false
	for key, value in points do
		if value > bestValue then
			best = key
			bestValue = value
			tied = false
		elseif value == bestValue then
			tied = true
		end
	end
	if tied then
		return nil
	end
	return best
end

-- Side that has already won enough rounds, or nil. At most one side can
-- qualify: a round win immediately ends the round and the match check runs
-- at round end.
local function roundChampion(state: MatchState): string?
	for key, wins in state.roundWins do
		if wins >= state.rules.roundsToWin then
			return key
		end
	end
	return nil
end

function MatchState.new(rules: MatchRules): MatchState
	if rules.style == "RoundBased" then
		if rules.roundsToWin < 1 then
			error("MatchState.new: roundsToWin must be >= 1 for RoundBased", 2)
		end
		if rules.sideSize < 1 then
			error("MatchState.new: sideSize must be >= 1 for RoundBased", 2)
		end
	else
		if rules.pointsToWin < 1 or rules.pointsPerKill < 1 then
			error("MatchState.new: pointsToWin and pointsPerKill must be >= 1 for Continuous", 2)
		end
	end
	if rules.countdownSeconds <= 0 or rules.roundEndSeconds < 0 or rules.roundSeconds < 0 then
		error("MatchState.new: timers must be positive (roundEndSeconds may be 0)", 2)
	end
	return {
		rules = rules,
		phase = "Lobby",
		roundNumber = 0,
		phaseTimeLeft = 0,
		roundWins = {},
		points = {},
		roundDeaths = {},
		winner = nil,
	}
end

-- Lobby -> Countdown. Any other phase is a server bug; fail loudly.
function MatchState.start(state: MatchState): (MatchState, { MatchEvent })
	if state.phase ~= "Lobby" then
		error(("MatchState.start: expected Lobby, got %s"):format(state.phase), 2)
	end
	local next = clone(state)
	next.phase = "Countdown"
	next.phaseTimeLeft = state.rules.countdownSeconds
	return next, { { kind = "CountdownStarted" } }
end

-- Ticks the clock (dt seconds) and applies phase transitions. Pure: the
-- input state is never mutated. Inactive phases (Lobby, MatchEnd) are no-ops.
function MatchState.advance(state: MatchState, dt: number): (MatchState, { MatchEvent })
	if state.phase ~= "Countdown" and state.phase ~= "RoundActive" and state.phase ~= "RoundEnd" then
		return state, {}
	end
	if dt < 0 then
		error("MatchState.advance: dt must be >= 0", 2)
	end

	local next = clone(state)
	local events: { MatchEvent } = {}
	next.phaseTimeLeft = math.max(0, next.phaseTimeLeft - dt)
	if next.phaseTimeLeft > 0 then
		return next, events
	end

	local rules = next.rules
	if next.phase == "Countdown" then
		next.phase = "RoundActive"
		next.roundNumber += 1
		next.phaseTimeLeft = rules.roundSeconds
		next.roundDeaths = {} -- fresh death tally every round
		local event: MatchEvent = { kind = "RoundStarted", roundNumber = next.roundNumber }
		table.insert(events, event)
	elseif next.phase == "RoundActive" then
		if rules.roundSeconds <= 0 then
			-- Elimination-only round: no time limit, stay active.
			return next, events
		elseif rules.style == "Continuous" then
			next.phase = "MatchEnd"
			next.winner = topScorer(next.points)
			local event: MatchEvent = { kind = "MatchEnded", winner = next.winner }
			table.insert(events, event)
		else
			next.phase = "RoundEnd"
			next.phaseTimeLeft = rules.roundEndSeconds
			local event: MatchEvent = { kind = "RoundEnded", winner = nil, reason = "Time" }
			table.insert(events, event)
		end
	else -- RoundEnd
		local champion = roundChampion(next)
		if champion ~= nil then
			next.phase = "MatchEnd"
			next.winner = champion
			local event: MatchEvent = { kind = "MatchEnded", winner = champion }
			table.insert(events, event)
		else
			next.phase = "Countdown"
			next.phaseTimeLeft = rules.countdownSeconds
			local event: MatchEvent = { kind = "CountdownStarted" }
			table.insert(events, event)
		end
	end
	return next, events
end

-- Records an elimination scored by `scorerKey`.
-- RoundBased + FirstElimination (Duel): the first elimination of a round
-- wins it for the scorer. RoundBased + TeamWipe (Team Duel): `victimSideKey`
-- loses one member; partial eliminations are recorded but the round continues,
-- and when that side reaches `rules.sideSize` deaths it is wiped -- the round
-- then goes to `scorerKey`, so the server must attribute the finishing blow
-- to a member of the surviving team (friendly-fire and environmental deaths
-- are the server's attribution problem, not this module's). Continuous:
-- awards pointsPerKill and ends the match at pointsToWin. Eliminations
-- outside RoundActive are ignored (stray shots between rounds). Pure.
function MatchState.registerElimination(
	state: MatchState,
	scorerKey: string,
	victimSideKey: string?
): (MatchState, { MatchEvent })
	if state.phase ~= "RoundActive" then
		return state, {}
	end

	local next = clone(state)
	local events: { MatchEvent } = {}
	local rules = next.rules

	if rules.style == "Continuous" then
		next.points[scorerKey] = (next.points[scorerKey] or 0) + rules.pointsPerKill
		if next.points[scorerKey] >= rules.pointsToWin then
			next.phase = "MatchEnd"
			next.winner = scorerKey
			local event: MatchEvent = { kind = "MatchEnded", winner = scorerKey }
			table.insert(events, event)
		end
		return next, events
	end

	local roundWinner: string? = nil
	if rules.roundEndsOn == "TeamWipe" then
		if victimSideKey == nil then
			error("MatchState.registerElimination: TeamWipe rules need a victimSideKey", 2)
		end
		next.roundDeaths[victimSideKey] = (next.roundDeaths[victimSideKey] or 0) + 1
		if next.roundDeaths[victimSideKey] >= rules.sideSize then
			roundWinner = scorerKey
		end
	else
		roundWinner = scorerKey
	end
	if roundWinner == nil then
		return next, events -- partial elimination; the round continues
	end

	next.roundWins[roundWinner] = (next.roundWins[roundWinner] or 0) + 1
	next.phase = "RoundEnd"
	next.phaseTimeLeft = rules.roundEndSeconds
	local event: MatchEvent = { kind = "RoundEnded", winner = roundWinner, reason = "Elimination" }
	table.insert(events, event)
	return next, events
end

-- Maps a Config/Modes.ModeRules row to MatchRules. Duel/Team Duel get 90-second
-- rounds (GAME_PLAN.md §7); Free For All uses its point rules with a single
-- timed round. Pure.
function MatchState.rulesFromMode(mode: ModeLike): MatchRules
	if mode.pointsToWin ~= nil then
		return {
			style = "Continuous",
			roundsToWin = 0,
			roundSeconds = mode.roundSeconds or FFA_ROUND_SECONDS,
			countdownSeconds = DEFAULT_COUNTDOWN_SECONDS,
			roundEndSeconds = 0,
			pointsToWin = mode.pointsToWin,
			pointsPerKill = mode.pointsPerKill or 1,
			roundEndsOn = "FirstElimination", -- unused by Continuous
			sideSize = 1,
		}
	end
	local teamSize = mode.teamSize or 1
	return {
		style = "RoundBased",
		roundsToWin = mode.roundsToWin or 5,
		roundSeconds = mode.roundSeconds or DUEL_ROUND_SECONDS,
		countdownSeconds = DEFAULT_COUNTDOWN_SECONDS,
		roundEndSeconds = DEFAULT_ROUND_END_SECONDS,
		pointsToWin = 0,
		pointsPerKill = 0,
		roundEndsOn = if teamSize > 1 then "TeamWipe" else "FirstElimination",
		sideSize = teamSize,
	}
end

return MatchState
