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

-- Team Duel shape with short timers and small squads (sideSize 3 keeps
-- wipe tests cheap); teamRules().sideSize is the only field tests override
-- beyond the timers.
local function teamRules(): MatchState.MatchRules
	local rules = MatchState.rulesFromMode(Modes.All.TeamDuel)
	rules.roundsToWin = 2 -- keep tests short
	rules.roundSeconds = 10
	rules.countdownSeconds = 2
	rules.roundEndSeconds = 1
	rules.sideSize = 3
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

	local bad3 = duelRules()
	bad3.sideSize = 0
	Harness.assertEquals(pcall(MatchState.new, bad3), false, "sideSize 0 rejected")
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
	Harness.assertEquals(duel.roundEndsOn, "FirstElimination", "duel ends rounds on first kill")
	Harness.assertEquals(duel.sideSize, 1, "duel side size")

	local team = MatchState.rulesFromMode(Modes.All.TeamDuel)
	Harness.assertEquals(team.style, "RoundBased", "team style")
	Harness.assertEquals(team.roundsToWin, 5, "team rounds")
	Harness.assertEquals(team.roundEndsOn, "TeamWipe", "team duel rounds end on a wipe")
	Harness.assertEquals(team.sideSize, 5, "team duel side size")

	local ffa = MatchState.rulesFromMode(Modes.All.FreeForAll)
	Harness.assertEquals(ffa.style, "Continuous", "ffa style")
	Harness.assertEquals(ffa.pointsToWin, 250, "ffa points")
	Harness.assertEquals(ffa.pointsPerKill, 2, "ffa per kill")
	Harness.assertEquals(ffa.roundSeconds, 480, "ffa round seconds")
	Harness.assertEquals(ffa.sideSize, 1, "ffa side size (unused)")
end)

Harness.test("advance is pure: input state is never mutated", function()
	local rules = duelRules()
	local state = activeRound(rules)
	MatchState.advance(state, 5)
	Harness.assertEquals(state.phase, "RoundActive", "phase untouched")
	Harness.assertEquals(state.roundNumber, 1, "round untouched")
	Harness.assertEquals(state.roundWins["p1"], nil, "scores untouched")
end)

-- TeamWipe (Team Duel): a round ends only when one side is fully
-- eliminated; the surviving team (scorer of the finishing blow) wins it.

Harness.test("TeamWipe: partial eliminations keep the round alive", function()
	local state = activeRound(teamRules())
	local next = state
	for _ = 1, 2 do
		next = MatchState.registerElimination(next, "teamA", "teamB")
	end
	Harness.assertEquals(next.phase, "RoundActive", "still active after 2 of 3 deaths")
	Harness.assertEquals(next.roundWins["teamA"], nil, "no round win yet")
	Harness.assertEquals(next.roundDeaths["teamB"], 2, "deaths recorded")
end)

Harness.test("TeamWipe: wiping a side ends the round for the surviving team", function()
	local state = activeRound(teamRules())
	state = MatchState.registerElimination(state, "teamA", "teamB")
	state = MatchState.registerElimination(state, "teamA", "teamB")
	local next, events = MatchState.registerElimination(state, "teamA", "teamB")
	Harness.assertEquals(next.phase, "RoundEnd", "round over")
	Harness.assertEquals(next.roundWins["teamA"], 1, "win credited to surviving team")
	Harness.assertEquals(next.roundWins["teamB"], nil, "wiped side scores nothing")
	Harness.assertEquals(#events, 1, "one event")
	Harness.assertEquals(events[1].kind, "RoundEnded", "event kind")
	Harness.assertEquals(events[1].winner, "teamA", "winner")
	Harness.assertEquals(events[1].reason, "Elimination", "reason")
end)

Harness.test("TeamWipe: round deaths reset each round", function()
	local rules = teamRules()
	local state = activeRound(rules)
	for _ = 1, 3 do
		state = MatchState.registerElimination(state, "teamA", "teamB")
	end
	state = MatchState.advance(state, rules.roundEndSeconds) -- RoundEnd -> Countdown
	state = MatchState.advance(state, rules.countdownSeconds) -- Countdown -> RoundActive 2
	Harness.assertEquals(state.roundNumber, 2, "round 2")
	Harness.assertEquals(state.roundDeaths["teamB"], nil, "death tally reset")
	local next = state
	for _ = 1, 2 do
		next = MatchState.registerElimination(next, "teamA", "teamB")
	end
	Harness.assertEquals(next.phase, "RoundActive", "round 2 still active after 2 deaths")
	Harness.assertEquals(next.roundWins["teamA"], 1, "only round 1's win stands")
end)

Harness.test("TeamWipe: first team to roundsToWin wins the match", function()
	local rules = teamRules()
	local state = activeRound(rules)
	for round = 1, 2 do
		for _ = 1, 3 do
			state = MatchState.registerElimination(state, "teamA", "teamB")
		end
		if round == 1 then
			state = MatchState.advance(state, rules.roundEndSeconds)
			state = MatchState.advance(state, rules.countdownSeconds)
		end
	end
	Harness.assertEquals(state.phase, "RoundEnd", "second round over")
	Harness.assertEquals(state.roundWins["teamA"], 2, "two round wins")
	local next, events = MatchState.advance(state, rules.roundEndSeconds)
	Harness.assertEquals(next.phase, "MatchEnd", "match over")
	Harness.assertEquals(next.winner, "teamA", "team wins")
	Harness.assertEquals(#events, 1, "one event")
	Harness.assertEquals(events[1].kind, "MatchEnded", "event kind")
end)

Harness.test("TeamWipe: victimSideKey is required", function()
	local state = activeRound(teamRules())
	local ok = pcall(function()
		MatchState.registerElimination(state, "teamA")
	end)
	Harness.assertEquals(ok, false, "missing victim side rejected")
end)

Harness.test("TeamWipe purity: input state is never mutated", function()
	local state = activeRound(teamRules())
	MatchState.registerElimination(state, "teamA", "teamB")
	Harness.assertEquals(state.phase, "RoundActive", "phase untouched")
	Harness.assertEquals(state.roundDeaths["teamB"], nil, "deaths untouched")
	Harness.assertEquals(state.roundWins["teamA"], nil, "scores untouched")
end)

return {}
