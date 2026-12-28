--!strict
-- Server-only match-start bus (Phase 3b): QueueService announces formed
-- ranked matches here; MatchService subscribes and runs them in place.
-- BindableEvents do not replicate, so this channel is strictly
-- server-internal; clients learn about a formed match through the
-- QueuedForMatch remote instead (GAME_PLAN §8: the server owns match truth).
--
-- The hub phase's teleport router will subscribe to the same bus and move
-- the roster onto a dedicated match server; until place IDs exist the
-- roster is already on this server, so matches start where they were
-- queued.
--
-- Same pattern as KillBus/MatchBus, one folder level up from its users.

local MatchStartBus = {}

export type StartRow = {
	userId: number,
	name: string,
	-- profile MMR captured at queue time (the Elo input for the match)
	mmr: number,
}

export type StartProposal = {
	-- Modes.ModeId name; ranked modes only (FreeForAll is never queued)
	modeId: string,
	teamA: { StartRow },
	teamB: { StartRow },
}

local matchStarted = Instance.new("BindableEvent")

-- Called by QueueService when a pairing tick forms a match.
function MatchStartBus.publish(proposal: StartProposal)
	matchStarted:Fire(proposal)
end

-- Called by MatchService (and later the teleport router) to subscribe.
function MatchStartBus.onMatchStart(handler: (proposal: StartProposal) -> ())
	matchStarted.Event:Connect(handler)
end

return MatchStartBus
