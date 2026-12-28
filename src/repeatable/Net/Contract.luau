--!strict
-- Networking contract: remote names + server-side payload validation.
-- Pure Luau (no Roblox types) so it is headless-testable; the Roblox-side
-- wiring created in Phase 1 references these names and validators.

local Contract = {}

Contract.RemoteEvents = {
	ShotReport = "ShotReport", -- client -> server: a shot was fired (server simulates)
	HitConfirmed = "HitConfirmed", -- server -> client: your shot registered (feedback/FX)
	QueuedForMatch = "QueuedForMatch", -- server -> client: teleport/lobby ready
	RoundEnd = "RoundEnd", -- server -> client: round result for HUD
	MatchResults = "MatchResults", -- server -> client: final scoreboard
	EmotePlayed = "EmotePlayed", -- client -> server: emote broadcast
	MatchUpdate = "MatchUpdate", -- server -> all clients: match state snapshot for the HUD
	KillFeed = "KillFeed", -- server -> all clients: one killfeed line (killer/victim/weapon)
	QueueJoin = "QueueJoin", -- client -> server: queue up for a ranked mode
	QueueLeave = "QueueLeave", -- client -> server: leave the queue
	QueueUpdate = "QueueUpdate", -- server -> client: queue status (queued, mode, wait, error)
}

Contract.RemoteFunctions = {
	LoadProfileSummary = "LoadProfileSummary", -- client -> server: rank/keys for HUD
	BuyCosmetic = "BuyCosmetic", -- client -> server: atomic key purchase (idempotent)
}

local function isFiniteNumber(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function validateVector(v: any, fieldPath: string): (boolean, string?)
	if type(v) ~= "table" then
		return false, fieldPath .. " must be a table (x, y, z)"
	end
	for _, axis in ipairs({ "x", "y", "z" }) do
		if not isFiniteNumber((v :: any)[axis]) then
			return false, fieldPath .. "." .. axis .. " must be a finite number"
		end
	end
	return true, nil
end

-- Server-authoritative shot reports: the client only reports; the server
-- simulates and decides. Malformed or missing fields are rejected outright.
function Contract.validateShotReport(payload: any): (boolean, string?)
	if type(payload) ~= "table" then
		return false, "payload must be a table"
	end
	local p = payload :: { [string]: any }
	if type(p.weaponId) ~= "string" or #p.weaponId == 0 then
		return false, "weaponId must be a non-empty string"
	end
	if not isFiniteNumber(p.clientTime) then
		return false, "clientTime must be a finite number"
	end
	local okOrigin, errOrigin = validateVector(p.origin, "origin")
	if not okOrigin then
		return false, errOrigin
	end
	local okDirection, errDirection = validateVector(p.direction, "direction")
	if not okDirection then
		return false, errDirection
	end
	return true, nil
end

return Contract
