--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)

local Arsenal = {}

function Arsenal.Level(player: Player): (number, number)
	local DataManager = Loader.DataManager
	local ok, xp = pcall(function()
		return if DataManager then DataManager:GetValue(player, "Xp") else 0
	end)
	local total = if ok and type(xp) == "number" then xp else 0
	return (PlayerLevel.FromXp(total)), total
end

function Arsenal.IsUnlocked(weapon: WeaponConfig.Weapon, level: number): boolean
	return level >= weapon.unlockLevel
end

function Arsenal.Unlocked(level: number): { string }
	local list = {}
	for _, id in WeaponConfig.Order do
		local weapon = WeaponConfig.Weapons[id]
		if weapon and Arsenal.IsUnlocked(weapon, level) then
			table.insert(list, id)
		end
	end
	return list
end

-- Limited weapons unlocked at this level, with their per-match ammo.
function Arsenal.Ammo(level: number, perkAmmoAdd: number): { [string]: number }
	local ammo = {}
	for _, id in Arsenal.Unlocked(level) do
		local base = WeaponConfig.Weapons[id].ammo
		if base then
			local bonus = if base >= WeaponConfig.PerkAmmoMinBase then math.max(0, math.floor(perkAmmoAdd)) else 0
			ammo[id] = base + bonus
		end
	end
	return ammo
end

function Arsenal.Snapshot(player: Player): { [string]: any }
	local level, xp = Arsenal.Level(player)
	return { level = level, xp = xp, unlocked = Arsenal.Unlocked(level) }
end

return Arsenal
