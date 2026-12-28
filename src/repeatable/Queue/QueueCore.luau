--!strict
-- Pure matchmaking core (step 19): party clustering, MMR pairing with an
-- expanding window, and party-aware team balancing for Team Duel. No Roblox
-- APIs and no mutation of inputs — the server owns the live queue and re-runs
-- formMatch after every proposal (same pattern as MatchState/Rewards).
--
-- Flow (GAME_PLAN §4): the queue service validates joins (profile
-- eligibility, party size), keeps one entry list per queued mode, and calls
-- formMatch on a tick. A proposal names the two teams; the router (teleport
-- wiring, blocked on place IDs) moves them into a match. FFA is deliberately
-- NOT queued — it is the public mid-join mode (step 20).

local QueueCore = {}

-- Expanding-window defaults: start tight (±50 MMR), widen 5 per second of
-- wait, and after WAIT_UNTIL_ANY match anyone. Tuned for low scale; the
-- options table overrides per call (specs use small numbers).
QueueCore.WINDOW_MIN = 50
QueueCore.WINDOW_GROWTH_PER_SECOND = 5
QueueCore.WAIT_UNTIL_ANY = 90

export type QueueEntry = {
	userId: number,
	name: string,
	-- rating used for pairing (profile.rank.mmr)
	mmr: number,
	-- shared id for party members; nil = solo queue
	partyId: string?,
	-- os.time() when the player joined the queue (injected for purity)
	joinedAt: number,
}

export type Cluster = {
	-- party members (solos form single-member clusters)
	entries: { QueueEntry },
	-- floor(mean mmr) — the cluster's rating
	mmr: number,
	-- seconds since the earliest member joined
	wait: number,
	joinedAt: number,
}

export type Team = {
	entries: { QueueEntry },
	mmr: number,
}

export type MatchProposal = {
	teamA: Team,
	teamB: Team,
	-- wait of the anchor (longest-waiting) cluster; informational
	wait: number,
}

export type Options = {
	windowMin: number?,
	growthPerSecond: number?,
	waitUntilAny: number?,
	maxStrikes: number?,
	minLevel: number?,
}

-- Deterministic cluster ordering: longest wait first, then earliest join,
-- then lowest user id. Every sort downstream builds on this so results are
-- reproducible for a given queue + clock.
local function byWaitDesc(a: Cluster, b: Cluster): boolean
	if a.wait ~= b.wait then
		return a.wait > b.wait
	end
	if a.joinedAt ~= b.joinedAt then
		return a.joinedAt < b.joinedAt
	end
	return a.entries[1].userId < b.entries[1].userId
end

-- Groups entries into party clusters, sorted longest-waiting first. Pure:
-- the input array is never mutated (entries are shared by reference but
-- never written to).
function QueueCore.clusterEntries(entries: { QueueEntry }, now: number): { Cluster }
	local byId: { [string]: Cluster } = {}
	local order: { string } = {}
	for _, entry in ipairs(entries) do
		local key = entry.partyId or ("solo:" .. entry.userId)
		local cluster = byId[key]
		if cluster == nil then
			cluster = { entries = {}, mmr = 0, wait = 0, joinedAt = entry.joinedAt }
			byId[key] = cluster
			table.insert(order, key)
		end
		table.insert(cluster.entries, entry)
		cluster.joinedAt = math.min(cluster.joinedAt, entry.joinedAt)
	end

	local clusters: { Cluster } = {}
	for _, key in ipairs(order) do
		local cluster = byId[key]
		local sum = 0
		for _, entry in ipairs(cluster.entries) do
			sum += entry.mmr
		end
		cluster.mmr = math.floor(sum / #cluster.entries)
		cluster.wait = math.max(0, now - cluster.joinedAt)
		table.insert(clusters, cluster)
	end
	table.sort(clusters, byWaitDesc)
	return clusters
end

-- Pairing window for a given wait: WINDOW_MIN growing linearly, unlimited
-- once the player has waited WAIT_UNTIL_ANY seconds.
function QueueCore.windowFor(wait: number, options: Options?): number
	local waitUntilAny = (options and options.waitUntilAny) or QueueCore.WAIT_UNTIL_ANY
	if wait >= waitUntilAny then
		return math.huge
	end
	local windowMin = (options and options.windowMin) or QueueCore.WINDOW_MIN
	local growth = (options and options.growthPerSecond) or QueueCore.WINDOW_GROWTH_PER_SECOND
	return windowMin + growth * wait
end

-- Proposes the next match from the queue, or nil when nothing is ready.
--
-- The anchor is the longest-waiting cluster: partners are drawn by MMR
-- proximity to it, and for 1v1 (teamSize 1) a partner must sit inside the
-- anchor's current window — so a tight duel never forms across a big gap,
-- while the window (and finally waitUntilAny) guarantees progress. For team
-- modes the fill is proximity-first + count-balanced (parties stay intact);
-- teams trade rating precision for form time and are only rejected when the
-- party sizes cannot split evenly.
--
-- Pure: inputs are never mutated or reordered. The caller removes the
-- proposed players from its queue and re-runs for the rest.
function QueueCore.formMatch(entries: { QueueEntry }, now: number, teamSize: number, options: Options?): MatchProposal?
	if teamSize < 1 then
		return nil
	end
	local clusters = QueueCore.clusterEntries(entries, now)
	if #clusters < 2 then
		return nil
	end

	local anchor = clusters[1]
	local window = QueueCore.windowFor(anchor.wait, options)

	-- Candidate partners, closest MMR to the anchor first (deterministic ties).
	local candidates: { Cluster } = {}
	for index = 2, #clusters do
		table.insert(candidates, clusters[index])
	end
	table.sort(candidates, function(a: Cluster, b: Cluster): boolean
		local distanceA = math.abs(a.mmr - anchor.mmr)
		local distanceB = math.abs(b.mmr - anchor.mmr)
		if distanceA ~= distanceB then
			return distanceA < distanceB
		end
		return byWaitDesc(a, b)
	end)

	local capacity = 2 * teamSize
	local selected: { Cluster } = { anchor }
	local selectedCount = #anchor.entries
	for _, candidate in ipairs(candidates) do
		if selectedCount >= capacity then
			break
		end
		if #candidate.entries > teamSize then
			continue -- a party larger than a team can never fit
		end
		if selectedCount + #candidate.entries > capacity then
			continue -- would overflow; smaller clusters may still fit
		end
		if teamSize == 1 and window ~= math.huge and math.abs(candidate.mmr - anchor.mmr) > window then
			continue -- outside the anchor's current window
		end
		table.insert(selected, candidate)
		selectedCount += #candidate.entries
	end

	if selectedCount < capacity then
		return nil
	end

	-- Balance by player count first (bigger clusters placed first so the
	-- lighter team can absorb them), MMR as tiebreak.
	table.sort(selected, function(a: Cluster, b: Cluster): boolean
		if #a.entries ~= #b.entries then
			return #a.entries > #b.entries
		end
		if a.mmr ~= b.mmr then
			return a.mmr > b.mmr
		end
		return byWaitDesc(a, b)
	end)

	local teamAClusters: { Cluster } = {}
	local teamBClusters: { Cluster } = {}
	local countA, countB = 0, 0
	for _, cluster in ipairs(selected) do
		if countA <= countB then
			table.insert(teamAClusters, cluster)
			countA += #cluster.entries
		else
			table.insert(teamBClusters, cluster)
			countB += #cluster.entries
		end
	end
	if countA ~= countB then
		-- Party sizes do not split evenly into two equal teams; retry on a
		-- later tick as waits and entries change.
		return nil
	end

	local function buildTeam(clusters: { Cluster }): Team
		local flat: { QueueEntry } = {}
		local sum = 0
		for _, cluster in ipairs(clusters) do
			for _, entry in ipairs(cluster.entries) do
				table.insert(flat, entry)
				sum += entry.mmr
			end
		end
		return { entries = flat, mmr = math.floor(sum / #flat) }
	end

	local teamA = buildTeam(teamAClusters)
	local teamB = buildTeam(teamBClusters)

	-- Duel quality gate: the 1v1 gap must fit the anchor's window (the
	-- per-candidate filter already enforces this; kept as a belt-and-braces
	-- check since team mmr can differ from entry mmr for parties).
	if teamSize == 1 and window ~= math.huge and math.abs(teamA.mmr - teamB.mmr) > window then
		return nil
	end

	return { teamA = teamA, teamB = teamB, wait = anchor.wait }
end

-- Returns a new list without the given player's entry. Pure.
function QueueCore.removeEntry(entries: { QueueEntry }, userId: number): { QueueEntry }
	local result: { QueueEntry } = {}
	for _, entry in ipairs(entries) do
		if entry.userId ~= userId then
			table.insert(result, entry)
		end
	end
	return result
end

-- Join validation shared by the queue service (step 19: "server validates
-- level, ban status, party"). Pure: the server reads the profile and passes
-- the facts in, so this stays testable without one.
function QueueCore.isEligible(strikes: number, level: number, options: Options?): (boolean, string?)
	local maxStrikes = (options and options.maxStrikes) or 3
	local minLevel = (options and options.minLevel) or 1
	if strikes >= maxStrikes then
		return false, "banned"
	end
	if level < minLevel then
		return false, "level"
	end
	return true, nil
end

function QueueCore.partyFitsTeam(partySize: number, teamSize: number): (boolean, string?)
	if partySize > teamSize then
		return false, "party too large for this mode"
	end
	return true, nil
end

return QueueCore
