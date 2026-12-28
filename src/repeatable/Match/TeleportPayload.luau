--!strict
-- Cross-server teleport payload (step 7, Phase 3b): the trusted handoff
-- data the teleport router carries in TeleportOptions:SetTeleportData from
-- the hub server to the reserved match server. The destination reads it
-- back from player:GetJoinData().TeleportData — server-side join data is
-- engine-trusted (the client-visible copy is spoofable and never read).
--
-- Pure module: builds the payload the router sends and validates the raw
-- join data the destination receives. No Roblox APIs and no cross-module
-- requires (same rule as Profile/MatchState) — game-semantic checks (mode
-- validity, team sizes) belong to MatchService, which already enforces
-- them; this module only guards the transport shape.

local TeleportPayload = {}

TeleportPayload.PAYLOAD_VERSION = 1

export type RosterRow = {
	userId: number,
	name: string,
	mmr: number,
}

export type Payload = {
	v: number,
	modeId: string,
	teamA: { RosterRow },
	teamB: { RosterRow },
}

-- Sanitizes one roster row: integer user id > 0, bounded name, finite
-- non-negative (integer) mmr. Returns nil on anything malformed.
local function sanitizeRow(raw: any): RosterRow?
	if type(raw) ~= "table" then
		return nil
	end
	local row = raw :: { [string]: any }
	local userId = row.userId
	if type(userId) ~= "number" or userId ~= math.floor(userId) or userId <= 0 then
		return nil
	end
	local name = row.name
	if type(name) ~= "string" or name == "" or #name > 64 then
		return nil
	end
	local mmr = row.mmr
	if type(mmr) ~= "number" or mmr ~= mmr or mmr == math.huge or mmr < 0 then
		return nil
	end
	return {
		userId = userId,
		name = name,
		mmr = math.max(0, math.floor(mmr)),
	}
end

-- Sanitizes one side: an array of rows, at least one member.
local function sanitizeSide(raw: any): { RosterRow }?
	if type(raw) ~= "table" then
		return nil
	end
	local rows: { RosterRow } = {}
	for _, entry in ipairs(raw :: { any }) do
		local row = sanitizeRow(entry)
		if row == nil then
			return nil
		end
		table.insert(rows, row)
	end
	if #rows == 0 then
		return nil
	end
	return rows
end

-- Builds the payload for the router to encode. Rows pass through as-is
-- (the queue's roster rows are already clean { userId, name, mmr }).
function TeleportPayload.build(modeId: string, teamA: { RosterRow }, teamB: { RosterRow }): Payload
	return {
		v = TeleportPayload.PAYLOAD_VERSION,
		modeId = modeId,
		teamA = teamA,
		teamB = teamB,
	}
end

-- Normalizes raw join data into a payload, or returns (nil, reason). The
-- shape is rebuilt from sanitized fields, never trusted in place, and
-- unknown fields are ignored (same stance as Profile.validate).
function TeleportPayload.validate(raw: any): (Payload?, string?)
	if type(raw) ~= "table" then
		return nil, "payload is not a table"
	end
	local data = raw :: { [string]: any }
	if data.v ~= TeleportPayload.PAYLOAD_VERSION then
		return nil,
			("unsupported payload version %s (expected %d)"):format(tostring(data.v), TeleportPayload.PAYLOAD_VERSION)
	end
	if type(data.modeId) ~= "string" or (data.modeId :: string) == "" then
		return nil, "modeId missing or not a string"
	end
	local teamA = sanitizeSide(data.teamA)
	if teamA == nil then
		return nil, "teamA missing, empty, or malformed"
	end
	local teamB = sanitizeSide(data.teamB)
	if teamB == nil then
		return nil, "teamB missing, empty, or malformed"
	end
	return {
		v = TeleportPayload.PAYLOAD_VERSION,
		modeId = data.modeId :: string,
		teamA = teamA,
		teamB = teamB,
	},
		nil
end

return TeleportPayload
