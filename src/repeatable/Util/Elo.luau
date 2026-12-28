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

-- Per-side rating deltas for a two-side match result (Phase 3b ranked
-- wiring). `sides` maps side key -> member ratings; the winning side is
-- scored against the average rating of the other side, and every member
-- receives their side's delta, rounded to whole points. A nil or unknown
-- winner (draw, or a forfeit with nobody standing) pays nobody: an empty
-- table comes back and the caller leaves mmrDelta nil (unrated).
function Elo.resolveSides(sides: { [string]: { number } }, winnerSide: string?): { [string]: number }
	if winnerSide == nil then
		return {}
	end
	-- Find the winning side's ratings and the other side without indexing:
	-- a missing key must not error.
	local winnerList: { number } = {}
	local loserSide: string = ""
	local loserList: { number } = {}
	local foundWinner = false
	local foundLoser = false
	for side, ratings in pairs(sides) do
		if side == winnerSide then
			winnerList = ratings
			foundWinner = true
		elseif not foundLoser then
			loserSide = side
			loserList = ratings
			foundLoser = true
		end
	end
	if not foundWinner or not foundLoser then
		return {}
	end
	if #winnerList == 0 or #loserList == 0 then
		return {}
	end
	local winnerTotal = 0
	local loserTotal = 0
	for _, rating in ipairs(winnerList) do
		winnerTotal += rating
	end
	for _, rating in ipairs(loserList) do
		loserTotal += rating
	end
	local winnerAvg = winnerTotal / #winnerList
	local loserAvg = loserTotal / #loserList
	local deltaWin = math.floor((Elo.update(winnerAvg, loserAvg, 1) - winnerAvg) + 0.5)
	local deltaLose = math.floor((Elo.update(loserAvg, winnerAvg, 0) - loserAvg) + 0.5)
	return { [winnerSide] = deltaWin, [loserSide] = deltaLose }
end

return Elo
