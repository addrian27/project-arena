--!strict
-- Pure Elo/MMR math. No Roblox dependencies, so it is headless-testable
-- under lune and shared unchanged by client display and server authority.

local Elo = {}

-- Probability that A scores against B (0..1).
function Elo.expectedScore(ratingA: number, ratingB: number): number
	return 1 / (1 + 10 ^ ((ratingB - ratingA) / 400))
end

-- score: 1 = win, 0.5 = draw, 0 = loss. Returns the updated rating.
function Elo.update(rating: number, opponentRating: number, score: number, kFactor: number?): number
	local k = kFactor or 32
	return rating + k * (score - Elo.expectedScore(rating, opponentRating))
end

-- Convenience for 1v1 resolution. Total rating is conserved.
function Elo.applyMatch(ratingA: number, ratingB: number, scoreA: number, kFactor: number?): (number, number)
	local newA = Elo.update(ratingA, ratingB, scoreA, kFactor)
	local newB = Elo.update(ratingB, ratingA, 1 - scoreA, kFactor)
	return newA, newB
end

return Elo
