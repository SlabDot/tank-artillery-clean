--!strict
-- The medal price of a crate drop for accounts that can't buy crates (MedalPriceConfig). Anything no enabled crate
-- drops has no price (those come from levels and rewards), and neither has anything sold for Robux: premium items
-- stay Robux-only.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CrateConfig = require(ReplicatedStorage.Shared.Config.Economy.CrateConfig)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.Weapons.ExplosionConfig)
local MedalPriceConfig = require(ReplicatedStorage.Shared.Config.Economy.MedalPriceConfig)
local PremiumShopConfig = require(ReplicatedStorage.Shared.Config.Economy.PremiumShopConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.Cosmetics.SkinConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)

export type Kind = "Weapon" | "Explosion" | "Skin"

local MedalPrice = {}

local function dropped(kind: string, id: string): boolean
	for _, crate in CrateConfig.Crates do
		if not crate.enabled then
			continue
		end
		for _, drop in crate.drops do
			if drop.kind == kind and drop.id == id then
				return true
			end
		end
	end
	return false
end

local function soldForRobux(kind: string, id: string): boolean
	if kind == "Weapon" then
		return PremiumShopConfig.WeaponProducts[id] ~= nil
	elseif kind == "Explosion" then
		return PremiumShopConfig.ExplosionProducts[id] ~= nil
	elseif kind == "Skin" then
		return PremiumShopConfig.SkinProducts[id] ~= nil
	end
	return false
end

function MedalPrice.Of(kind: string, id: string): number?
	if not dropped(kind, id) or soldForRobux(kind, id) then
		return nil
	end
	if kind == "Weapon" then
		local weapon = WeaponConfig.Weapons[id]
		return if weapon then MedalPriceConfig.Weapon[weapon.rarity] else nil
	elseif kind == "Explosion" then
		local explosion = ExplosionConfig.Get(id)
		return if explosion then MedalPriceConfig.Explosion[explosion.tier] else nil
	elseif kind == "Skin" then
		local skin = SkinConfig.Get(id)
		return if skin then MedalPriceConfig.Skin[skin.tier] else nil
	end
	return nil
end

-- Every item of a kind some enabled crate drops: what the crate-free shop sells, for Medals or (premium) Robux.
function MedalPrice.Drops(kind: Kind): { string }
	local seen: { [string]: boolean } = {}
	local list = {}
	for _, crate in CrateConfig.Crates do
		if not crate.enabled then
			continue
		end
		for _, drop in crate.drops do
			if drop.kind == kind and not seen[drop.id] then
				seen[drop.id] = true
				table.insert(list, drop.id)
			end
		end
	end
	return list
end

return MedalPrice
