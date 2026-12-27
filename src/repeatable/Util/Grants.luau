--!strict
-- Idempotent reward-grant helpers (anti-dupe). Pure functions over a
-- processed-keys table; the server persists `processed` with the profile
-- so retries (crash recovery, re-teleport) can never double-grant.

local Grants = {}

-- Deterministic key for one grantable event, e.g. "match-42|7|keys".
function Grants.makeKey(matchId: string, playerId: number, grantType: string): string
	return ("%s|%d|%s"):format(matchId, playerId, grantType)
end

function Grants.alreadyGranted(processed: { [string]: boolean }, key: string): boolean
	return processed[key] == true
end

-- Claims a grant exactly once: returns the key the first time, nil afterwards.
function Grants.claimOnce(processed: { [string]: boolean }, key: string): string?
	if Grants.alreadyGranted(processed, key) then
		return nil
	end
	processed[key] = true
	return key
end

return Grants
