--!strict
-- Server-only match lifecycle bus (Phase 3a): MatchService announces finished
-- matches here; ProfileStore (economy/results) and any future consumer
-- subscribe. BindableEvents do not replicate, so this channel is strictly
-- server-internal; clients learn about results through the MatchResults
-- remote instead (GAME_PLAN §8: the server owns match truth).
--
-- Same pattern as KillBus, one folder level up from the services that use it.

local MatchBus = {}

export type PlayerRow = {
	userId: number,
	name: string,
	-- confirmed eliminations by this player during the match
	kills: number,
	-- points (Continuous modes) or round wins (RoundBased modes)
	score: number,
	-- true/false when the match had a winner for this side; nil on a draw
	won: boolean?,
	-- Elo delta for rated modes (Duel/Team Duel); nil means unrated
	-- (FreeForAll, draws, and forfeits with nobody standing)
	mmrDelta: number?,
}

export type MatchSummary = {
	-- unique per match (server GUID) — the idempotency key for rewards
	matchId: string,
	-- Modes.ModeId name, for display/routing
	mode: string,
	-- winning side key: "p" .. userId in FFA/Duel, "teamA"/"teamB" in
	-- Team Duel; nil on a draw
	winner: string?,
	-- players present when the match ended
	players: { PlayerRow },
}

local matchEnded = Instance.new("BindableEvent")

-- Called by MatchService when the state machine emits MatchEnded.
function MatchBus.publish(summary: MatchSummary)
	matchEnded:Fire(summary)
end

-- Called by ProfileStore (and any future consumer) to subscribe.
function MatchBus.onMatchEnded(handler: (summary: MatchSummary) -> ())
	matchEnded.Event:Connect(handler)
end

return MatchBus
