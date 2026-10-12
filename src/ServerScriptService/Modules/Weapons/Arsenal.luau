--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local PlayerLevel = require(ReplicatedStorage.Shared.Util.Data.PlayerLevel)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)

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
	return not weapon.paid and level >= weapon.unlockLevel
end

-- Won from a crate: a War Crate weapon, or a free weapon ahead of its level.
function Arsenal.Owns(player: Player, weaponId: string): boolean
	local DataManager = Loader.DataManager
	return DataManager ~= nil and DataManager:GetValue(player, `OwnedWeapons.{weaponId}`) == true
end

-- Whether the player may bring this weapon: unlocked by level, or won from a crate.
function Arsenal.Has(player: Player, weapon: WeaponConfig.Weapon): boolean
	return Arsenal.IsUnlocked(weapon, (Arsenal.Level(player))) or Arsenal.Owns(player, weapon.id)
end

-- Every weapon the player has, in WeaponConfig.Order.
function Arsenal.ForPlayer(player: Player): { string }
	local level = Arsenal.Level(player)
	local list = {}
	for _, id in WeaponConfig.Order do
		local weapon = WeaponConfig.Weapons[id]
		if weapon and (Arsenal.IsUnlocked(weapon, level) or Arsenal.Owns(player, id)) then
			table.insert(list, id)
		end
	end
	return list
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

function Arsenal.Snapshot(player: Player): { [string]: any }
	local level, xp = Arsenal.Level(player)
	return { level = level, xp = xp, unlocked = Arsenal.ForPlayer(player) }
end

return Arsenal
