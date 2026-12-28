--!strict
-- Place ID registry (step 7, GAME_PLAN §7): the published places this
-- experience runs on. Pure data, headless-testable — the values used to
-- live in dev/places.json (a pre-build note); this module is now the single
-- source of truth because the build bakes these in.
--
-- Single-place pattern: players join the hub and queue there, and the
-- teleport router (BUILD v11) creates reserved match servers from the hub
-- place ID on demand — no second place needed. matchDuel/matchPublic stay
-- nil until separate per-mode places are published. A nil hub disables the
-- teleport hop: QueueService then publishes "local" proposals and matches
-- start in place (the pre-router behavior).

export type Places = {
	-- Hub place players join and queue on; reserved match servers are
	-- created from this place ID (TeleportOptions.ReservedServerId).
	hub: number?,
	-- Future per-mode places (nil = everything runs on the hub place).
	matchDuel: number?,
	matchPublic: number?,
}

local Places: Places = {
	hub = 71176590881643,
	matchDuel = nil,
	matchPublic = nil,
}

return Places
