--!strict
-- Ranked tiers keyed by MMR. Boundaries are inclusive at the lower edge.
-- Pure data + pure lookup, headless-testable.

export type RankTier = "Bronze" | "Silver" | "Gold" | "Platinum" | "Diamond" | "Rival" | "Legend"

local Ranks = {}

Ranks.Tiers = {
	{ name = "Bronze", minMMR = 0 },
	{ name = "Silver", minMMR = 1100 },
	{ name = "Gold", minMMR = 1250 },
	{ name = "Platinum", minMMR = 1400 },
	{ name = "Diamond", minMMR = 1550 },
	{ name = "Rival", minMMR = 1750 },
	{ name = "Legend", minMMR = 1950 },
} :: { { name: RankTier, minMMR: number } }

function Ranks.tierForMMR(mmr: number): RankTier
	local current: RankTier = "Bronze"
	for _, tier in ipairs(Ranks.Tiers) do
		if mmr >= tier.minMMR then
			current = tier.name
		end
	end
	return current
end

return Ranks
