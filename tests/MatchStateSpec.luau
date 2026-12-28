--!strict
-- MatchStateSpec: Phase 2 match-flow rules (pure state machine).

local Harness = require("./harness")
local MatchState = require("../src/repeatable/Match/MatchState")
local Modes = require("../src/repeatable/Config/Modes")

local function duelRules(): MatchState.MatchRules
	local rules = MatchState.rulesFromMode(Modes.All.Duel)
	rules.roundsToWin = 2 -- keep tests short
	rules.roundSeconds = 10
	rules.countdownSeconds = 2
	rules.roundEndSeconds = 1
	return rules
end

local function ffaRules(): MatchState.MatchRules
	local rules = MatchState.rulesFromMode(Modes.All.FreeForAll)
	rules.pointsToWin = 4
	rules.pointsPerKill = 2
	rules.roundSeconds = 100
	rules.countdownSeconds = 2
	rules.roundEndSeconds = 0
	return rules
end

-- Builds a state sitting in RoundActive, round 1.
local function activeRound(rules: MatchState.MatchRules): MatchState.MatchState
	local state = MatchState.new(rules)
	state = MatchState.start(state)
	state = MatchState.advance(state, rules.countdownSeconds)
	return state
end

Harness.test("new: starts in Lobby with empty scores", function()
	local state = MatchState.new(duelRules())
	Harness.assertEquals(state.phase, "Lobby", "phase")
	Harness.assertEquals(state.roundNumber, 0, "roundNumber")
	Harness.assertEquals(state.roundWins["p1"], nil, "no wins yet")
	Harness.assertEquals(state.winner, nil, "no winner")
end)

Harness.test("new: rejects invalid rules", function()
	local bad = duelRules()
	bad.roundsToWin = 0
	Harness.assertEquals(pcall(MatchState.new, bad), false, "roundsToWin 0 rejected")

	local bad2 = ffaRules()
	bad2.pointsPerKill = 0
	Harness.assertEquals(pcall(MatchState.new, bad2), false, "pointsPerKill 0 rejected")
end)

Harness.test("start: Lobby -> Countdown, input untouched", function()
	local state = MatchState.new(duelRules())
	local next, events = MatchState.start(state)
	Harness.assertEquals(next.phase, "Countdown", "phase")
	Harness.assertEquals(next.phaseTimeLeft, 2, "countdown time")
	Harness.assertEquals(#events, 1, "one event")
	Harness.assertEquals(events[1].kind, "CountdownStarted", "event kind")
	Harness.assertEquals(state.phase, "Lobby", "input untouched")
end)

Harness.test("start: rejects non-Lobby", function()
	local state = MatchState.new(duelRules())
	state = MatchState.start(state) -- now in Countdown
	Harness.assertEquals(pcall(MatchState.start, state), false, "second start rejected")
end)

Harness.test("advance: countdown expiry starts round 1", function()
	local state = MatchState.new(duelRules())
	state = MatchState.start(state)
	local mid = MatchState.advance(state, 1.5)
	Harness.assertEquals(mid.phase, "Countdown", "still counting down")

	local next, events = MatchState.advance(mid, 0.5)
	Harness.assertEquals(next.phase, "RoundActive", "active")
	Harness.assertEquals(next.roundNumber, 1, "round 1")
	Harness.assertEquals(next.phaseTimeLeft, 10, "round timer")
	Harness.assertEquals(events[1].kind, "RoundStarted", "event kind")
	Harness.assertEquals(events[1].roundNumber, 1, "round number")
end)

Harness.test("advance: rounds with no time limit never expire", function()
	local rules = duelRules()
	rules.roundSeconds = 0
	local state = activeRound(rules)
	state = MatchState.advance(state, 1000)
	Harness.assertEquals(state.phase, "RoundActive", "still active")
end)

Harness.test("RoundBased: first elimination wins the round", function()
	local state = activeRound(duelRules())
	local next, events = MatchState.registerElimination(state, "p1")
	Harness.assertEquals(next.roundWins["p1"], 1, "win counted")
	Harness.assertEquals(next.phase, "RoundEnd", "round over")
	Harness.assertEquals(events[1].kind, "RoundEnded", "event kind")
	Harness.assertEquals(events[1].winner, "p1", "winner")
	Harness.assertEquals(events[1].reason, "Elimination", "reason")
end)

Harness.test("RoundBased: eliminations outside RoundActive are ignored", function()
	local state = MatchState.new(duelRules())
	state = MatchState.start(state) -- Countdown
	local next, events = MatchState.registerElimination(state, "p1")
	Harness.assertEquals(next, state, "same state table")
	Harness.assertEquals(#events, 0, "no events")
end)

Harness.test("RoundBased: round timeout is a draw round", function()
	local state = activeRound(duelRules())
	local next, events = MatchState.advance(state, 10)
	Harness.assertEquals(next.phase, "RoundEnd", "phase")
	Harness.assertEquals(events[1].winner, nil, "no winner")
	Harness.assertEquals(events[1].reason, "Time", "reason")
end)

Harness.test("RoundBased: round end flows into the next countdown", function()
	local rules = duelRules()
	local state = activeRound(rules)
	state = MatchState.advance(state, rules.roundSeconds) -- timeout -> RoundEnd
	state = MatchState.advance(state, rules.roundEndSeconds) -- -> Countdown
	Harness.assertEquals(state.phase, "Countdown", "countdown")
	Harness.assertEquals(state.roundNumber, 1, "round number waits for RoundStarted")
end)

Harness.test("RoundBased: reaching roundsToWin ends the match", function()
	local rules = duelRules()
	local state = activeRound(rules)
	state = MatchState.registerElimination(state, "p1") -- p1 wins round 1
	state = MatchState.advance(state, rules.roundEndSeconds) -- -> Countdown
	state = MatchState.advance(state, rules.countdownSeconds) -- -> RoundActive (round 2)
	Harness.assertEquals(state.roundNumber, 2, "round 2")
	state = MatchState.registerElimination(state, "p1") -- p1 wins round 2 -> match point reached
	state = MatchState.advance(state, rules.roundEndSeconds) -- RoundEnd expires -> MatchEnd
	Harness.assertEquals(state.phase, "MatchEnd", "phase")
	Harness.assertEquals(state.winner, "p1", "winner")
	Harness.assertEquals(state.roundWins["p1"], 2, "wins")
end)

Harness.test("Continuous: kills award points without ending the round", function()
	local state = activeRound(ffaRules())
	local next, events = MatchState.registerElimination(state, "p1")
	Harness.assertEquals(next.points["p1"], 2, "points")
	Harness.assertEquals(next.phase, "RoundActive", "still active")
	Harness.assertEquals(#events, 0, "no events")
end)

Harness.test("Continuous: reaching pointsToWin ends the match", function()
	local state = activeRound(ffaRules())
	state = MatchState.registerElimination(state, "p1")
	state = MatchState.registerElimination(state, "p2")
	state = MatchState.registerElimination(state, "p1") -- 4 points
	Harness.assertEquals(state.phase, "MatchEnd", "phase")
	Harness.assertEquals(state.winner, "p1", "winner")
	Harness.assertEquals(state.points["p2"], 2, "loser points kept")
end)

Harness.test("Continuous: timeout ends the match for the leader", function()
	local rules = ffaRules()
	local state = activeRound(rules)
	state = MatchState.registerElimination(state, "p1")
	state = MatchState.advance(state, rules.roundSeconds)
	Harness.assertEquals(state.phase, "MatchEnd", "phase")
	Harness.assertEquals(state.winner, "p1", "winner")
end)

Harness.test("Continuous: tied timeout has no winner", function()
	local rules = ffaRules()
	local state = activeRound(rules)
	state = MatchState.registerElimination(state, "p1")
	state = MatchState.registerElimination(state, "p2")
	state = MatchState.advance(state, rules.roundSeconds)
	Harness.assertEquals(state.phase, "MatchEnd", "phase")
	Harness.assertEquals(state.winner, nil, "no winner on tie")
end)

Harness.test("rulesFromMode: shipped modes map correctly", function()
	local duel = MatchState.rulesFromMode(Modes.All.Duel)
	Harness.assertEquals(duel.style, "RoundBased", "duel style")
	Harness.assertEquals(duel.roundsToWin, 5, "duel rounds")
	Harness.assertEquals(duel.roundSeconds, 90, "duel round seconds")

	local team = MatchState.rulesFromMode(Modes.All.TeamDuel)
	Harness.assertEquals(team.style, "RoundBased", "team style")
	Harness.assertEquals(team.roundsToWin, 5, "team rounds")

	local ffa = MatchState.rulesFromMode(Modes.All.FreeForAll)
	Harness.assertEquals(ffa.style, "Continuous", "ffa style")
	Harness.assertEquals(ffa.pointsToWin, 250, "ffa points")
	Harness.assertEquals(ffa.pointsPerKill, 2, "ffa per kill")
	Harness.assertEquals(ffa.roundSeconds, 480, "ffa round seconds")
end)

Harness.test("advance is pure: input state is never mutated", function()
	local rules = duelRules()
	local state = activeRound(rules)
	MatchState.advance(state, 5)
	Harness.assertEquals(state.phase, "RoundActive", "phase untouched")
	Harness.assertEquals(state.roundNumber, 1, "round untouched")
	Harness.assertEquals(state.roundWins["p1"], nil, "scores untouched")
end)

return {}
