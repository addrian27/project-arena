--!strict
-- Weapon configuration: single source of truth for client presentation and
-- server-side combat simulation. Pure data + pure validation (headless-testable).
-- Balance numbers are starting values; tune via playtesting (GAME_PLAN.md §12).

export type WeaponCategory = "Primary" | "Secondary" | "Melee" | "Utility"
export type WeaponTier = "Standard" | "Prime" | "Contraband"

export type Weapon = {
	id: string,
	name: string,
	category: WeaponCategory,
	tier: WeaponTier,
	damage: number,
	headshotMultiplier: number,
	fireRateRpm: number,
	magSize: number,
	reloadSeconds: number,
	spreadDegrees: number,
	rangeStuds: number,
	hitscan: boolean,
}

local Weapons = {}

local CATEGORIES: { [string]: boolean } = {
	Primary = true,
	Secondary = true,
	Melee = true,
	Utility = true,
}

local TIERS: { [string]: boolean } = {
	Standard = true,
	Prime = true,
	Contraband = true,
}

Weapons.All = {
	{
		id = "ar_karma",
		name = "Karma",
		category = "Primary",
		tier = "Standard",
		damage = 24,
		headshotMultiplier = 1.5,
		fireRateRpm = 600,
		magSize = 30,
		reloadSeconds = 2.1,
		spreadDegrees = 1.1,
		rangeStuds = 350,
		hitscan = true,
	},
	{
		id = "ar_stormcaller",
		name = "Stormcaller",
		category = "Primary",
		tier = "Prime",
		damage = 27,
		headshotMultiplier = 1.4,
		fireRateRpm = 520,
		magSize = 28,
		reloadSeconds = 2.3,
		spreadDegrees = 0.9,
		rangeStuds = 400,
		hitscan = true,
	},
	{
		id = "smg_viper",
		name = "Viper",
		category = "Primary",
		tier = "Standard",
		damage = 17,
		headshotMultiplier = 1.35,
		fireRateRpm = 900,
		magSize = 32,
		reloadSeconds = 1.8,
		spreadDegrees = 1.8,
		rangeStuds = 200,
		hitscan = true,
	},
	{
		id = "sniper_longshot",
		name = "Longshot",
		category = "Primary",
		tier = "Standard",
		damage = 95,
		headshotMultiplier = 2.0,
		fireRateRpm = 45,
		magSize = 5,
		reloadSeconds = 3.2,
		spreadDegrees = 0.1,
		rangeStuds = 1000,
		hitscan = true,
	},
	{
		id = "sg_breach",
		name = "Breach",
		category = "Primary",
		tier = "Standard",
		damage = 12,
		headshotMultiplier = 1.0,
		fireRateRpm = 150,
		magSize = 8,
		reloadSeconds = 2.8,
		spreadDegrees = 4.5,
		rangeStuds = 120,
		hitscan = true,
	},
	{
		id = "pistol_snub",
		name = "Snub",
		category = "Secondary",
		tier = "Standard",
		damage = 26,
		headshotMultiplier = 1.6,
		fireRateRpm = 320,
		magSize = 12,
		reloadSeconds = 1.4,
		spreadDegrees = 0.8,
		rangeStuds = 250,
		hitscan = true,
	},
	{
		id = "revolver_warden",
		name = "Warden",
		category = "Secondary",
		tier = "Prime",
		damage = 55,
		headshotMultiplier = 1.8,
		fireRateRpm = 160,
		magSize = 6,
		reloadSeconds = 2.2,
		spreadDegrees = 0.5,
		rangeStuds = 300,
		hitscan = true,
	},
	{
		id = "katana",
		name = "Katana",
		category = "Melee",
		tier = "Standard",
		damage = 65,
		headshotMultiplier = 1.0,
		fireRateRpm = 120,
		magSize = 0,
		reloadSeconds = 0,
		spreadDegrees = 0,
		rangeStuds = 12,
		hitscan = false,
	},
	{
		id = "hammer",
		name = "Hammer",
		category = "Melee",
		tier = "Standard",
		damage = 100,
		headshotMultiplier = 1.0,
		fireRateRpm = 60,
		magSize = 0,
		reloadSeconds = 0,
		spreadDegrees = 0,
		rangeStuds = 14,
		hitscan = false,
	},
	{
		id = "flashbang",
		name = "Flashbang",
		category = "Utility",
		tier = "Standard",
		damage = 0,
		headshotMultiplier = 1.0,
		fireRateRpm = 60,
		magSize = 1,
		reloadSeconds = 5.0,
		spreadDegrees = 0,
		rangeStuds = 60,
		hitscan = false,
	},
} :: { Weapon }

Weapons.ByID = {} :: { [string]: Weapon }
for _, weapon in ipairs(Weapons.All) do
	Weapons.ByID[weapon.id] = weapon
end

-- Validates one weapon row. Returns (true, nil) or (false, reason).
function Weapons.validate(weapon: Weapon): (boolean, string?)
	if type(weapon.id) ~= "string" or #weapon.id == 0 then
		return false, "id must be a non-empty string"
	end
	if type(weapon.name) ~= "string" or #weapon.name == 0 then
		return false, weapon.id .. ": name must be a non-empty string"
	end
	if not CATEGORIES[weapon.category] then
		return false, weapon.id .. ": unknown category " .. tostring(weapon.category)
	end
	if not TIERS[weapon.tier] then
		return false, weapon.id .. ": unknown tier " .. tostring(weapon.tier)
	end
	if type(weapon.damage) ~= "number" or weapon.damage < 0 then
		return false, weapon.id .. ": damage must be >= 0"
	end
	if type(weapon.headshotMultiplier) ~= "number" or weapon.headshotMultiplier < 1 then
		return false, weapon.id .. ": headshotMultiplier must be >= 1"
	end
	if type(weapon.fireRateRpm) ~= "number" or weapon.fireRateRpm <= 0 then
		return false, weapon.id .. ": fireRateRpm must be > 0"
	end
	if type(weapon.magSize) ~= "number" or weapon.magSize < 0 then
		return false, weapon.id .. ": magSize must be >= 0"
	end
	if type(weapon.reloadSeconds) ~= "number" or weapon.reloadSeconds < 0 then
		return false, weapon.id .. ": reloadSeconds must be >= 0"
	end
	if type(weapon.spreadDegrees) ~= "number" or weapon.spreadDegrees < 0 then
		return false, weapon.id .. ": spreadDegrees must be >= 0"
	end
	if type(weapon.rangeStuds) ~= "number" or weapon.rangeStuds <= 0 then
		return false, weapon.id .. ": rangeStuds must be > 0"
	end
	if type(weapon.hitscan) ~= "boolean" then
		return false, weapon.id .. ": hitscan must be a boolean"
	end
	return true, nil
end

-- Validates the whole catalog, including id uniqueness. Called by CI tests.
function Weapons.validateAll(): (boolean, string?)
	local seen: { [string]: boolean } = {}
	for _, weapon in ipairs(Weapons.All) do
		local ok, err = Weapons.validate(weapon)
		if not ok then
			return false, err
		end
		if seen[weapon.id] then
			return false, "duplicate weapon id: " .. weapon.id
		end
		seen[weapon.id] = true
	end
	return true, nil
end

return Weapons
