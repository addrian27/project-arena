--!strict
-- Server-only match-start bus (Phase 3b): QueueService announces formed
-- ranked matches here; MatchService subscribes and runs them in place.
-- BindableEvents do not replicate, so this channel is strictly
-- server-internal; clients learn about a formed match through the
-- QueuedForMatch remote instead (GAME_PLAN §8: the server owns match truth).
--
-- The teleport router (BUILD v11) subscribes to the same bus: proposals
-- marked "teleport" are moved to a reserved match server (TeleportAsync);
-- everything else starts in place. The destination server republishes the
-- claimed roster as "local" with an arrival grace window (see the router).
--
-- Same pattern as KillBus/MatchBus, one folder level up from its users.

local MatchStartBus = {}

export type StartRow = {
	userId: number,
	name: string,
	-- profile MMR captured at queue time (the Elo input for the match)
	mmr: number,
}

export type StartTransport = "local" | "teleport"

export type StartProposal = {
	-- Modes.ModeId name; ranked modes only (FreeForAll is never queued)
	modeId: string,
	teamA: { StartRow },
	teamB: { StartRow },
	-- Where the match should run (Phase 3b teleport router): "teleport" =
	-- the router moves the roster to a reserved match server; "local" =
	-- MatchService starts it on this server. QueueService sets this from
	-- Config/Places (a configured hub means teleport); the destination
	-- router republishes "local" with graceSeconds for the arrival window.
	transport: StartTransport,
	-- Destination side only: seconds MatchService waits for the roster to
	-- land before starting (all present) or forfeiting the missing sides
	-- (window expired). nil = start immediately (the roster is already
	-- here — the hub's in-place path).
	graceSeconds: number?,
}

local matchStarted = Instance.new("BindableEvent")

-- Called by QueueService when a pairing tick forms a match, and by the
-- teleport router (its in-place fallback and the destination-side claim).
function MatchStartBus.publish(proposal: StartProposal)
	matchStarted:Fire(proposal)
end

-- Called by MatchService (and later the teleport router) to subscribe.
function MatchStartBus.onMatchStart(handler: (proposal: StartProposal) -> ())
	matchStarted.Event:Connect(handler)
end

return MatchStartBus
