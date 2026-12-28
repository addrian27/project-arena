--!strict
-- Server-only kill bus: CombatService announces confirmed eliminations here,
-- MatchService consumes them for scoring and the killfeed. BindableEvents do
-- not replicate, so this channel is strictly server-to-server; clients learn
-- about kills through the KillFeed remote instead (GAME_PLAN §8: the server
-- owns match truth).

local KillBus = {}

local killed = Instance.new("BindableEvent")

-- Called by CombatService when a shot is confirmed as a kill.
function KillBus.publish(killerUserId: number, victimName: string, weaponId: string)
	killed:Fire(killerUserId, victimName, weaponId)
end

-- Called by MatchService (and any future consumer) to subscribe.
function KillBus.onKilled(handler: (killerUserId: number, victimName: string, weaponId: string) -> ())
	killed.Event:Connect(handler)
end

return KillBus
