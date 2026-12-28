--!strict
-- Specs for the pure matchmaking core (step 19): expanding window, party
-- clustering, duel proximity pairing, team balance, validation. Runs headless
-- under lune via tests/run.luau.

local Harness = require("./harness")
local QueueCore = require("../src/repeatable/Queue/QueueCore")

-- Small numbers so window math stays readable: window(wait) = 10 + wait,
-- unlimited after 60s.
local TIGHT: QueueCore.Options = { windowMin = 10, growthPerSecond = 1, waitUntilAny = 60 }

local function entry(userId: number, mmr: number, joinedAt: number, partyId: string?): QueueCore.QueueEntry
	return { userId = userId, name = "P" .. userId, mmr = mmr, partyId = partyId, joinedAt = joinedAt }
end

-- Sorted "1,3,5" rendering of a proposal's userIds (harness equality is
-- scalar-only).
local function proposalUserIds(proposal: QueueCore.MatchProposal): string
	local ids: { number } = {}
	for _, team in ipairs({ proposal.teamA, proposal.teamB }) do
		for _, entry in ipairs(team.entries) do
			table.insert(ids, entry.userId)
		end
	end
	table.sort(ids)
	return table.concat(ids, ",")
end

local function teamIds(team: QueueCore.Team): string
	local ids: { number } = {}
	for _, entry in ipairs(team.entries) do
		table.insert(ids, entry.userId)
	end
	table.sort(ids)
	return table.concat(ids, ",")
end

-- windowFor: linear growth, unlimited past waitUntilAny, defaults sane
Harness.test("windowFor grows with wait and unlocks at waitUntilAny", function()
	Harness.assertEquals(QueueCore.windowFor(0, TIGHT), 10, "window at 0s")
	Harness.assertEquals(QueueCore.windowFor(35, TIGHT), 45, "window at 35s")
	Harness.assertEquals(QueueCore.windowFor(60, TIGHT), math.huge, "window at waitUntilAny")
	Harness.assertEquals(QueueCore.windowFor(500, TIGHT), math.huge, "window past waitUntilAny")
	Harness.assertEquals(QueueCore.windowFor(0), QueueCore.WINDOW_MIN, "default window at 0s")
	Harness.assertEquals(
		QueueCore.windowFor(10),
		QueueCore.WINDOW_MIN + 10 * QueueCore.WINDOW_GROWTH_PER_SECOND,
		"default growth"
	)
	Harness.assertEquals(QueueCore.windowFor(QueueCore.WAIT_UNTIL_ANY), math.huge, "default unlock")
end)

-- clusterEntries: party grouping, floor-mean rating, wait from earliest join,
-- longest-waiting first
Harness.test("clusterEntries groups parties and orders by wait", function()
	local clusters = QueueCore.clusterEntries({
		entry(1, 1000, 900, "team"),
		entry(2, 1010, 950, "team"),
		entry(3, 1200, 1000),
	}, 1000)
	Harness.assertEquals(#clusters, 2, "two clusters")
	Harness.assertEquals(
		teamIds({ entries = clusters[1].entries, mmr = clusters[1].mmr }),
		"1,2",
		"party cluster first (longer wait)"
	)
	Harness.assertEquals(clusters[1].mmr, 1005, "party mmr is floor of the mean")
	Harness.assertEquals(clusters[1].wait, 100, "party wait counts from earliest join")
	Harness.assertEquals(clusters[2].mmr, 1200, "solo cluster mmr")
	Harness.assertEquals(clusters[2].wait, 0, "solo wait")
end)

Harness.test("formMatch: two close solo players pair", function()
	local proposal = QueueCore.formMatch({
		entry(1, 1000, 1000),
		entry(2, 1005, 1000),
	}, 1000, 1, TIGHT)
	Harness.assertTrue(proposal ~= nil, "pair formed")
	if proposal then
		Harness.assertEquals(proposalUserIds(proposal), "1,2", "the two players face off")
		Harness.assertEquals(proposal.wait, 0, "anchor wait reported")
	end
end)

Harness.test("formMatch: gap outside the window does not pair", function()
	local proposal = QueueCore.formMatch({
		entry(1, 1000, 1000),
		entry(2, 1050, 1000),
	}, 1000, 1, TIGHT)
	Harness.assertEquals(proposal, nil, "50 gap > 10 window at 0s wait")
end)

Harness.test("formMatch: the window expands with wait", function()
	local proposal = QueueCore.formMatch({
		entry(1, 1000, 960), -- waited 40s: window is now 50
		entry(2, 1045, 1000),
	}, 1000, 1, TIGHT)
	Harness.assertTrue(proposal ~= nil, "45 gap fits the widened window")
end)

Harness.test("formMatch: waitUntilAny pairs any gap", function()
	local proposal = QueueCore.formMatch({
		entry(1, 1000, 900), -- waited 100s >= 60
		entry(2, 5000, 1000),
	}, 1000, 1, TIGHT)
	Harness.assertTrue(proposal ~= nil, "unlimited window after waitUntilAny")
end)

Harness.test("formMatch: the anchor picks its closest partner", function()
	-- All joined at the same instant; anchor is userId 1 (tiebreak), which
	-- must take userId 3 (gap 0) over userId 2 (gap 1).
	local proposal = QueueCore.formMatch({
		entry(1, 1000, 1000),
		entry(2, 1001, 1000),
		entry(3, 1000, 1000),
	}, 1000, 1, TIGHT)
	Harness.assertTrue(proposal ~= nil, "pair formed")
	if proposal then
		Harness.assertEquals(proposalUserIds(proposal), "1,3", "closest partner wins")
	end
end)

Harness.test("formMatch: fewer than two clusters never forms", function()
	Harness.assertEquals(QueueCore.formMatch({}, 1000, 1, TIGHT), nil, "empty queue")
	Harness.assertEquals(QueueCore.formMatch({ entry(1, 1000, 1000) }, 1000, 1, TIGHT), nil, "single player")
end)

Harness.test("formMatch: a party can never play a 1v1 queue", function()
	-- Validation rejects this server-side; the core also refuses defensively.
	local proposal = QueueCore.formMatch({
		entry(1, 1000, 1000),
		entry(2, 1000, 1000, "party"),
		entry(3, 1000, 1000, "party"),
	}, 1000, 1, TIGHT)
	Harness.assertEquals(proposal, nil, "party of 2 cannot fit a team of 1")
end)

Harness.test("formMatch: parties stay on the same team (2v2)", function()
	local proposal = QueueCore.formMatch({
		entry(1, 1000, 990, "p1"),
		entry(2, 1000, 990, "p1"),
		entry(3, 1100, 992, "p2"),
		entry(4, 1100, 992, "p2"),
	}, 1000, 2, TIGHT)
	Harness.assertTrue(proposal ~= nil, "match formed")
	if proposal then
		Harness.assertEquals(#proposal.teamA.entries, 2, "teamA size")
		Harness.assertEquals(#proposal.teamB.entries, 2, "teamB size")
		local a, b = teamIds(proposal.teamA), teamIds(proposal.teamB)
		Harness.assertTrue(a == "1,2" or a == "3,4", "party 1 intact on one team")
		Harness.assertTrue(b == "1,2" or b == "3,4", "party 2 intact on the other")
		Harness.assertTrue(a ~= b, "distinct teams")
	end
end)

Harness.test("formMatch: mixed cluster sizes balance into equal teams (3v3)", function()
	-- Clusters: 3 + 2 + 2 + 1 = 8 players, capacity 6. The anchor (the 3-party)
	-- plus the closest clusters must fill exactly: 3 + 2 + 1.
	local proposal = QueueCore.formMatch({
		entry(1, 1000, 990, "big"),
		entry(2, 1000, 990, "big"),
		entry(3, 1000, 990, "big"),
		entry(4, 1400, 992, "p1"),
		entry(5, 1400, 992, "p1"),
		entry(6, 1410, 994, "p2"),
		entry(7, 1410, 994, "p2"),
		entry(8, 1405, 996),
	}, 1000, 3, TIGHT)
	Harness.assertTrue(proposal ~= nil, "match formed")
	if proposal then
		Harness.assertEquals(#proposal.teamA.entries, 3, "teamA size")
		Harness.assertEquals(#proposal.teamB.entries, 3, "teamB size")
		local a, b = teamIds(proposal.teamA), teamIds(proposal.teamB)
		Harness.assertTrue(a == "1,2,3" or b == "1,2,3", "anchor party intact on one team")
		Harness.assertTrue(a ~= b, "distinct teams")
	end
end)

Harness.test("formMatch: parties that cannot split evenly return nil", function()
	-- Three parties of 2 in a 3v3 queue: 6 players fill the match, but no
	-- even split exists (one team would carry two parties).
	local proposal = QueueCore.formMatch({
		entry(1, 1000, 990, "p1"),
		entry(2, 1000, 990, "p1"),
		entry(3, 1001, 992, "p2"),
		entry(4, 1001, 992, "p2"),
		entry(5, 1002, 994, "p3"),
		entry(6, 1002, 994, "p3"),
	}, 1000, 3, TIGHT)
	Harness.assertEquals(proposal, nil, "no even party split")
end)

Harness.test("formMatch: oversized parties are skipped, solos still form", function()
	local proposal = QueueCore.formMatch({
		entry(1, 1000, 990),
		entry(2, 1010, 992),
		entry(3, 990, 994),
		entry(4, 1020, 996),
		entry(5, 1005, 998, "big"),
		entry(6, 1005, 998, "big"),
		entry(7, 1005, 998, "big"),
	}, 1000, 2, TIGHT)
	Harness.assertTrue(proposal ~= nil, "match formed from solos")
	if proposal then
		Harness.assertEquals(proposalUserIds(proposal), "1,2,3,4", "party of 3 excluded from a 2v2")
	end
end)

Harness.test("removeEntry drops one player and leaves the input untouched", function()
	local entries = {
		entry(1, 1000, 990),
		entry(2, 1000, 992),
		entry(3, 1000, 994),
	}
	local remaining = QueueCore.removeEntry(entries, 2)
	Harness.assertEquals(#remaining, 2, "one removed")
	Harness.assertEquals(teamIds({ entries = remaining, mmr = 0 }), "1,3", "order preserved")
	Harness.assertEquals(#entries, 3, "input untouched")
end)

Harness.test("isEligible: strikes and level gates", function()
	local ok, reason = QueueCore.isEligible(2, 1, nil)
	Harness.assertTrue(ok, "clean player eligible by default")
	Harness.assertEquals(reason, nil, "no reason when eligible")

	ok, reason = QueueCore.isEligible(3, 50, nil)
	Harness.assertFalse(ok, "default max strikes bans at 3")
	Harness.assertEquals(reason, "banned", "ban reason")

	ok, reason = QueueCore.isEligible(0, 0, nil)
	Harness.assertFalse(ok, "level below default minimum")
	Harness.assertEquals(reason, "level", "level reason")

	ok = QueueCore.isEligible(1, 5, { maxStrikes = 1, minLevel = 5 })
	Harness.assertFalse(ok, "custom strike limit")
	ok = QueueCore.isEligible(0, 5, { maxStrikes = 1, minLevel = 5 })
	Harness.assertTrue(ok, "custom limits passed")
end)

Harness.test("partyFitsTeam: party size must fit one team", function()
	local ok, reason = QueueCore.partyFitsTeam(2, 2)
	Harness.assertTrue(ok, "equal size fits")
	Harness.assertEquals(reason, nil, "no reason when fitting")
	ok, reason = QueueCore.partyFitsTeam(3, 2)
	Harness.assertFalse(ok, "oversized party rejected")
	Harness.assertEquals(reason, "party too large for this mode", "reason text")
end)

Harness.test("formMatch is deterministic and pure", function()
	local entries = {
		entry(1, 1000, 990),
		entry(2, 1005, 992),
		entry(3, 1000, 994),
		entry(4, 1002, 996),
	}
	local first = QueueCore.formMatch(entries, 1000, 1, TIGHT)
	local second = QueueCore.formMatch(entries, 1000, 1, TIGHT)
	Harness.assertTrue(first ~= nil and second ~= nil, "both runs formed")
	if first and second then
		Harness.assertEquals(proposalUserIds(first), proposalUserIds(second), "same pairing twice")
		Harness.assertEquals(teamIds(first.teamA), teamIds(second.teamA), "same teamA twice")
	end
	Harness.assertEquals(#entries, 4, "queue untouched")
end)

return {}
