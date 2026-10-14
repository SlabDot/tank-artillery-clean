--!strict
-- An item's own rarity: a weapon's, or a skin's, explosion's or sticker's tier. The ODDS panel and the reward reveal
-- both read it here, so one item is the same colour everywhere (WeaponConfig.Rarities, Common to Mythic).
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

local ItemRarity = {}

-- The rarity of the item `kind` `id`, or nil when it has none (Medals, XP, keys). A `kind` of "Any" looks the id up
-- as any item, for a duplicate that paid out as something else.
function ItemRarity.Of(kind: string, id: string): string?
	local weapon = if kind == "Weapon" or kind == "Any" then WeaponConfig.Weapons[id] else nil
	if weapon then
		return weapon.rarity
	end
	local item: any = if kind == "Skin"
		then SkinConfig.Get(id)
		elseif kind == "Explosion" then ExplosionConfig.Get(id)
		elseif kind == "Sticker" then StickerConfig.Get(id)
		elseif kind == "Any" then SkinConfig.Get(id) or ExplosionConfig.Get(id) or StickerConfig.Get(id)
		else nil
	return if item then item.tier else nil
end

-- 1 for Common up to 6 for Mythic; 0 for an unknown name.
function ItemRarity.Rank(name: string): number
	for index, info in WeaponConfig.Rarities do
		if info.id == name then
			return index
		end
	end
	return 0
end

function ItemRarity.Color(name: string): Color3
	local info = WeaponConfig.Rarities[ItemRarity.Rank(name)]
	return if info then info.color else Color3.new(1, 1, 1)
end

return ItemRarity
