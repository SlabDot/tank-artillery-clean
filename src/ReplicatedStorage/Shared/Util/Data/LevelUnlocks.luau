--!strict

local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local LevelConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/LevelConfig")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

-- One thing a level gives, shaped like a crate's reward so the reveal can show it.
export type Unlock = { kind: string, id: string?, amount: number? }

-- Kinds that unlock something to play with, rather than pay out currency or items.
local PLAYABLE: { [string]: boolean } = { Weapon = true, Skin = true, Explosion = true, Fuel = true }

local LevelUnlocks = {}

-- Everything reaching `level` gives: what unlocks with the level itself (weapons, skins, effects, fuel)
-- and what RewardsConfig pays out for it (Medals, crate items, ...).
function LevelUnlocks.At(level: number): { Unlock }
	local list: { Unlock } = {}
	for id, weapon in WeaponConfig.Weapons do
		if weapon.unlockLevel == level and not weapon.paid then
			table.insert(list, { kind = "Weapon", id = id })
		end
	end
	for _, skin in SkinConfig.Skins do
		if skin.unlockLevel == level then
			table.insert(list, { kind = "Skin", id = skin.id })
		end
	end
	for _, explosion in ExplosionConfig.Explosions do
		if explosion.unlockLevel == level then
			table.insert(list, { kind = "Explosion", id = explosion.id })
		end
	end
	for _, bonus in TankConfig.FuelBonuses do
		if bonus.level == level then
			table.insert(list, { kind = "Fuel", amount = bonus.fuel })
		end
	end
	local reward = RewardsConfig.LevelRewards[level]
	local grants = reward and reward.grants
	if grants then
		for _, grant in grants do
			local unlock: Unlock = { kind = grant.kind :: string, id = grant.id, amount = grant.amount }
			table.insert(list, unlock)
		end
	end
	return list
end

-- Everything gained going from `before` up to `after`, in level order.
function LevelUnlocks.Between(before: number, after: number): { Unlock }
	local list: { Unlock } = {}
	for level = before + 1, after do
		for _, unlock in LevelUnlocks.At(level) do
			table.insert(list, unlock)
		end
	end
	return list
end

-- The next level above `level` that unlocks something to play with, and that unlock.
function LevelUnlocks.Next(level: number): (number?, Unlock?)
	for next = level + 1, LevelConfig.MaxLevel do
		for _, unlock in LevelUnlocks.At(next) do
			if PLAYABLE[unlock.kind] then
				return next, unlock
			end
		end
	end
	return nil, nil
end

function LevelUnlocks.IsPlayable(unlock: Unlock): boolean
	return PLAYABLE[unlock.kind] == true
end

function LevelUnlocks.Name(unlock: Unlock): string
	local id = unlock.id or ""
	if unlock.kind == "Weapon" then
		local weapon = WeaponConfig.Weapons[id]
		return if weapon then weapon.name else id
	elseif unlock.kind == "Skin" then
		for _, skin in SkinConfig.Skins do
			if skin.id == id then
				return skin.name
			end
		end
	elseif unlock.kind == "Explosion" then
		for _, explosion in ExplosionConfig.Explosions do
			if explosion.id == id then
				return explosion.name
			end
		end
	elseif unlock.kind == "Fuel" then
		return `+{unlock.amount or 0} Fuel`
	elseif unlock.kind == "Medals" then
		return `{unlock.amount or 0} Medals`
	elseif unlock.kind == "Item" then
		local item = CrateConfig.Items[id]
		return if item then item.name else id
	end
	return id
end

-- The unlock's render, or "" for kinds whose art lives on the UI (fuel, medals, crate items).
function LevelUnlocks.Image(unlock: Unlock): string
	local id = unlock.id or ""
	if unlock.kind == "Weapon" then
		return ImagesConfig.Weapon(id)
	elseif unlock.kind == "Skin" then
		return ImagesConfig.Skin(id)
	elseif unlock.kind == "Explosion" then
		return ImagesConfig.Explosion(id)
	end
	return ""
end

return LevelUnlocks
