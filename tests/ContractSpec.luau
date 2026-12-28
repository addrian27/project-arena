--!strict
local Harness = require("./harness")
local Contract = require("../src/repeatable/Net/Contract")

local function validShot(): any
	return {
		weaponId = "ar_karma",
		clientTime = 12.5,
		origin = { x = 1, y = 2, z = 3 },
		direction = { x = 0, y = 0, z = -1 },
	}
end

Harness.test("validateShotReport: accepts well-formed payload", function()
	local ok, err = Contract.validateShotReport(validShot())
	Harness.assertTrue(ok, err or "unknown error")
end)

Harness.test("validateShotReport: rejects non-table payloads", function()
	Harness.assertFalse(Contract.validateShotReport("nope"))
	Harness.assertFalse(Contract.validateShotReport(nil))
	Harness.assertFalse(Contract.validateShotReport(42))
end)

Harness.test("validateShotReport: rejects missing or invalid fields", function()
	local p = validShot()
	p.direction = nil
	Harness.assertFalse(Contract.validateShotReport(p), "missing direction")

	local q = validShot()
	q.origin = { x = 1, y = 2, z = "far" }
	Harness.assertFalse(Contract.validateShotReport(q), "non-numeric z")

	local r = validShot()
	r.weaponId = ""
	Harness.assertFalse(Contract.validateShotReport(r), "empty weaponId")

	local s = validShot()
	s.clientTime = math.huge
	Harness.assertFalse(Contract.validateShotReport(s), "non-finite clientTime")
end)

Harness.test("remote name tables are populated", function()
	local eventCount, functionCount = 0, 0
	-- Cast to an open table: pairs() needs {[K]: V} and these records are
	-- closed types under strict analysis.
	for _ in pairs(Contract.RemoteEvents :: { [string]: any }) do
		eventCount += 1
	end
	for _ in pairs(Contract.RemoteFunctions :: { [string]: any }) do
		functionCount += 1
	end
	Harness.assertTrue(eventCount >= 5, "expected several remote events")
	Harness.assertTrue(functionCount >= 2, "expected several remote functions")
end)

Harness.test("match remotes are declared (Phase 2)", function()
	Harness.assertTrue(Contract.RemoteEvents.MatchUpdate == "MatchUpdate", "MatchUpdate name")
	Harness.assertTrue(Contract.RemoteEvents.KillFeed == "KillFeed", "KillFeed name")
end)

Harness.test("queue remotes are declared (Phase 3b)", function()
	Harness.assertTrue(Contract.RemoteEvents.QueueJoin == "QueueJoin", "QueueJoin name")
	Harness.assertTrue(Contract.RemoteEvents.QueueLeave == "QueueLeave", "QueueLeave name")
	Harness.assertTrue(Contract.RemoteEvents.QueueUpdate == "QueueUpdate", "QueueUpdate name")
	Harness.assertTrue(Contract.RemoteEvents.QueuedForMatch == "QueuedForMatch", "QueuedForMatch name")
end)

return {}
