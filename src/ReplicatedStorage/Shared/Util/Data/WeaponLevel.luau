--!strict

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")

local WeaponLevel = {}

local function growth(values: { number }, level: number): number
	local base = values[1]
	local at = values[math.clamp(level, 1, #values)]
	if not base or base <= 0 or not at then
		return 1
	end
	return at / base
end

-- Damage and blast multipliers a weapon level adds over level 1.
function WeaponLevel.Multipliers(weaponId: string, level: number): (number, number)
	local stats = WeaponUpgradeConfig.Stats[weaponId]
	if not stats or level <= 1 then
		return 1, 1
	end
	return growth(stats.damage, level), growth(stats.blast, level)
end

-- Returns the weapon as fired at `level`, plus the damage and blast multipliers that level adds.
-- The returned weapon is a copy only when its spread changes, so callers must not mutate it.
function WeaponLevel.Apply(weapon: WeaponConfig.Weapon, level: number): (WeaponConfig.Weapon, number, number)
	local damageMul, blastMul = WeaponLevel.Multipliers(weapon.id, level)
	local stats = WeaponUpgradeConfig.Stats[weapon.id]
	local key = stats and stats.spreadKey
	if not stats or not key or level <= 1 or type(weapon.tune[key]) ~= "number" then
		return weapon, damageMul, blastMul
	end
	local spreadMul = growth(stats.spread, level)
	if spreadMul == 1 then
		return weapon, damageMul, blastMul
	end
	local tune = table.clone(weapon.tune)
	tune[key] *= spreadMul
	local leveled = table.clone(weapon)
	leveled.tune = tune
	return leveled, damageMul, blastMul
end

-- Removes the parts of a cloned weapon model that belong to a higher level: a part named `...Lv<n>` is shown from
-- level n on.
function WeaponLevel.ShowParts(model: Instance, level: number)
	for _, part in model:GetDescendants() do
		local from = tonumber(part.Name:match("Lv(%d+)$"))
		if from and from > level and part.Parent then
			part:Destroy()
		end
	end
end

-- Total weapon XP needed to reach the level after `level`, or nil at the max level.
function WeaponLevel.XpForNext(level: number): number?
	local step = WeaponUpgradeConfig.Levels[level + 1]
	return if level < WeaponUpgradeConfig.MaxLevel and step then step.xp else nil
end

-- Shots that land several blasts, each dealing `share` of the damage; nil for one blast.
local function hitCount(weapon: WeaponConfig.Weapon): number?
	local tune = weapon.tune
	local count = if weapon.behavior == "Waves"
		then (tune.waves or 1) * (tune.perWave or 1)
		elseif weapon.behavior == "Drops" or weapon.behavior == "Zipper" then tune.count
		else nil
	return if count and count > 1 and tune.share then count else nil
end

-- A weapon's top damage at `level`, as cards show it. A multi-hit weapon's maxDamage is never dealt by one blast, so
-- it reads as each hit and how many there are ("48 x6").
function WeaponLevel.DamageText(weapon: WeaponConfig.Weapon, level: number): string
	local damageMul = WeaponLevel.Multipliers(weapon.id, level)
	local damage = math.floor(weapon.maxDamage * damageMul + 0.5)
	local hits = hitCount(weapon)
	return if hits then string.format("%d x%d", math.floor(damage * weapon.tune.share + 0.5), hits) else tostring(damage)
end

return WeaponLevel
