--!strict
local Harness = require("./harness")
local TeleportPayload = require("../src/repeatable/Match/TeleportPayload")

local function duelPayload(): TeleportPayload.Payload
	return TeleportPayload.build(
		"Duel",
		{ { userId = 1, name = "Alice", mmr = 1200 } },
		{ { userId = 2, name = "Bob", mmr = 1250 } }
	)
end

Harness.test("build → validate round-trips a payload", function()
	local decoded, reason = TeleportPayload.validate(duelPayload())
	Harness.assertEquals(reason, nil)
	Harness.assertTrue(decoded ~= nil, "expected a payload")
	local payload = decoded :: TeleportPayload.Payload
	Harness.assertEquals(payload.v, TeleportPayload.PAYLOAD_VERSION)
	Harness.assertEquals(payload.modeId, "Duel")
	Harness.assertEquals(#payload.teamA, 1)
	Harness.assertEquals(payload.teamA[1].userId, 1)
	Harness.assertEquals(payload.teamA[1].name, "Alice")
	Harness.assertEquals(payload.teamB[1].mmr, 1250)
end)

Harness.test("validate rejects a wrong version", function()
	local raw = duelPayload()
	raw.v = 99
	local payload, reason = TeleportPayload.validate(raw)
	Harness.assertEquals(payload, nil)
	Harness.assertTrue(reason ~= nil, "expected a rejection reason")
end)

Harness.test("validate rejects malformed shapes", function()
	local emptySide = duelPayload()
	emptySide.teamB = {}
	Harness.assertEquals((TeleportPayload.validate(emptySide)), nil)

	local badUserId = duelPayload()
	badUserId.teamA = { { userId = -5, name = "x", mmr = 0 } }
	Harness.assertEquals((TeleportPayload.validate(badUserId)), nil)

	local noMode = duelPayload()
	noMode.modeId = ""
	Harness.assertEquals((TeleportPayload.validate(noMode)), nil)

	Harness.assertEquals((TeleportPayload.validate("not a table")), nil)
	Harness.assertEquals((TeleportPayload.validate(nil)), nil)
end)

Harness.test("validate sanitizes rows and ignores unknown fields", function()
	local raw = {
		v = 1,
		modeId = "TeamDuel",
		teamA = { { userId = 7, name = "Cara", mmr = 1300.7, extra = "junk" } },
		teamB = { { userId = 8, name = "Dan", mmr = 1200 } },
		someFutureField = true,
	}
	local payload = (TeleportPayload.validate(raw))
	Harness.assertTrue(payload ~= nil, "expected a payload")
	local decoded = payload :: TeleportPayload.Payload
	Harness.assertEquals(decoded.modeId, "TeamDuel")
	Harness.assertEquals(decoded.teamA[1].mmr, 1300) -- floored, clamped
	Harness.assertEquals(decoded.teamA[1].userId, 7)
	Harness.assertEquals((decoded :: { [string]: any }).someFutureField, nil)
end)

return {}
