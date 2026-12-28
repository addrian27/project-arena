--!strict
-- Teleport handoff registry (step 7, Phase 3b): marks players the teleport
-- router is moving to a reserved match server. ProfileStore skips the
-- leave-save for marked players — the destination server loads each profile
-- and becomes its sole writer. Without the skip, the hub's leave-save would
-- stamp a fresh profile lock, and the destination's match-end save (Elo +
-- rewards, typically minutes later) would be aborted by that lock (locks
-- are honored for 300 s — often longer than the whole handoff).
--
-- Marks are consume-once with a short TTL: a teleport that fails leaves the
-- player on the hub, and the mark expires long before their real leave, so
-- the hub still saves normally in that case.
--
-- Same bus-style pattern as KillBus/MatchBus/MatchStartBus, one folder
-- level up from its users (server-local state; no Roblox APIs).

local TeleportHandoff = {}

local TTL_SECONDS = 90

local marks: { [number]: number } = {}

-- Called by the teleport router right after TeleportAsync accepts a roster.
function TeleportHandoff.mark(userId: number)
	marks[userId] = os.time()
end

-- Called by ProfileStore on leave/shutdown: returns true (and clears the
-- mark) when the player was marked within the TTL, meaning another server
-- owns the profile from here on and this server must not write.
function TeleportHandoff.consume(userId: number): boolean
	local markedAt = marks[userId]
	if markedAt == nil then
		return false
	end
	marks[userId] = nil
	return (os.time() - markedAt) < TTL_SECONDS
end

return TeleportHandoff
