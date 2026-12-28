--!strict
-- Pure damage model: hit zones, headshot multipliers, range falloff.
-- Used by the server combat core; headless-testable (no Roblox types).

local Weapons = require("../Config/Weapons")

local Damage = {}

Damage.FALLOFF_START_FRAC = 0.5 -- full damage up to this fraction of rangeStuds
Damage.FALLOFF_MIN_MULTIPLIER = 0.7 -- damage multiplier at max range
Damage.LEG_MULTIPLIER = 0.85

export type HitZone = "Head" | "Body" | "Legs"

local LEG_PARTS: { [string]: boolean } = {
	LeftLeg = true,
	RightLeg = true,
	LeftFoot = true,
	RightFoot = true,
	LeftUpperLeg = true,
	RightUpperLeg = true,
	LeftLowerLeg = true,
	RightLowerLeg = true,
}

-- Maps a Roblox part name to a hit zone (R6 + R15 names).
-- Unknown parts default to Body (walls etc. are handled before this is called).
function Damage.zoneForPartName(partName: string): HitZone
	if partName == "Head" then
		return "Head"
	elseif LEG_PARTS[partName] then
		return "Legs"
	end
	return "Body"
end

-- Linear falloff: 1.0 up to FALLOFF_START_FRAC of range, down to
-- FALLOFF_MIN_MULTIPLIER at range, clamped beyond.
function Damage.falloffMultiplier(distance: number, rangeStuds: number): number
	local startDistance = rangeStuds * Damage.FALLOFF_START_FRAC
	if distance <= startDistance then
		return 1
	elseif distance >= rangeStuds then
		return Damage.FALLOFF_MIN_MULTIPLIER
	end
	local t = (distance - startDistance) / (rangeStuds - startDistance)
	return 1 - t * (1 - Damage.FALLOFF_MIN_MULTIPLIER)
end

function Damage.compute(weapon: Weapons.Weapon, zone: HitZone, distance: number): number
	local zoneMultiplier: number
	if zone == "Head" then
		zoneMultiplier = weapon.headshotMultiplier
	elseif zone == "Legs" then
		zoneMultiplier = Damage.LEG_MULTIPLIER
	else
		zoneMultiplier = 1
	end
	local falloff = Damage.falloffMultiplier(math.max(distance, 0), weapon.rangeStuds)
	return weapon.damage * zoneMultiplier * falloff
end

return Damage
