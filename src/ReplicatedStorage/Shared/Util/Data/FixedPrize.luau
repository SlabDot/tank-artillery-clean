--!strict
-- What a paid random reward pays instead where paid random items are restricted. CrateService publishes it as the
-- player's `FixedPrize_<id>` attribute ("Kind:id", or "Medals:<n>"), so an offer can name it before anything is bought.
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

local PREFIX = "FixedPrize_"

export type Prize = { kind: string, id: string, label: string, image: string }

local FixedPrize = {}

local function nameOf(kind: string, id: string): string?
	if kind == "Skin" then
		local skin = SkinConfig.Get(id)
		return skin and skin.name
	elseif kind == "Explosion" then
		local explosion = ExplosionConfig.Get(id)
		return explosion and explosion.name
	elseif kind == "Weapon" then
		local weapon = WeaponConfig.Weapons[id]
		return weapon and weapon.name
	elseif kind == "Sticker" then
		local sticker = StickerConfig.Get(id)
		return sticker and sticker.name
	end
	return nil
end

local function imageOf(kind: string, id: string): string
	if kind == "Skin" then
		return ImagesConfig.Skin(id)
	elseif kind == "Explosion" then
		return ImagesConfig.Explosion(id)
	elseif kind == "Weapon" then
		return ImagesConfig.Weapon(id)
	end
	return ImagesConfig.Reward(kind)
end

-- The fixed prize of crate or item `id` for `player`, or nil where paid random items are allowed.
function FixedPrize.Read(player: Player, id: string): Prize?
	local value = player:GetAttribute(PREFIX .. id)
	if type(value) ~= "string" then
		return nil
	end
	local kind, rest = string.match(value, "^(%a+):(.+)$")
	if not kind or not rest then
		return nil
	end
	local name = nameOf(kind, rest)
	local label = if name then string.upper(name) else `{rest} {string.upper(kind)}`
	return { kind = kind, id = rest, label = label, image = imageOf(kind, rest) }
end

function FixedPrize.Changed(player: Player, id: string): RBXScriptSignal
	return player:GetAttributeChangedSignal(PREFIX .. id)
end

return FixedPrize
