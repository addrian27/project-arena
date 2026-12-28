--!strict
-- Live session registry (Phase 3b): ProfileStore publishes each loaded
-- profile here at join and withdraws it at leave, so services that need a
-- player's live stats (queue eligibility, MMR) have a read path without
-- reaching into ProfileStore itself (a script with no public API).
--
-- Entries reference the LIVE profile table (Rewards mutates it in place), so
-- readers always see fresh MMR/level/strikes without refresh calls.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Profile = require(ReplicatedStorage:WaitForChild("Save"):WaitForChild("Profile"))

local SessionRegistry = {}

export type Session = {
	name: string,
	profile: Profile.Profile,
}

local sessions: { [number]: Session } = {}

function SessionRegistry.register(userId: number, name: string, profile: Profile.Profile)
	sessions[userId] = { name = name, profile = profile }
end

function SessionRegistry.get(userId: number): Session?
	return sessions[userId]
end

function SessionRegistry.unregister(userId: number)
	sessions[userId] = nil
end

return SessionRegistry
