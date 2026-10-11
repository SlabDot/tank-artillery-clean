--!strict
-- The Weapons panel's cards for each tab, and what its big button does for each: EQUIP an owned item, BUY one sold
-- for Robux, UNLOCK AT LV n (opens Level Rewards) for a level unlock, or GET (opens the shop on it) for a crate drop.
-- An item a crate can drop also offers that crate on a second button.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local CrateConfig = require(ReplicatedStorage.Shared.Config.CrateConfig)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)
local PremiumShopConfig = require(ReplicatedStorage.Shared.Config.PremiumShopConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local StickerConfig = require(ReplicatedStorage.Shared.Config.StickerConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.WeaponUpgradeConfig)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local WeaponLevel = require(ReplicatedStorage.Shared.Util.WeaponLevel)
local CardKit = require(script.Parent.Parent:WaitForChild("Lobby"):WaitForChild("CardKit"))
local LobbyPanels = require(script.Parent.Parent:WaitForChild("Lobby"):WaitForChild("LobbyPanels"))
local ArenaArsenal = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("ArenaArsenal"))
local WeaponView = require(script.Parent:WaitForChild("WeaponView"))
local ShopText = require(script.Parent:WaitForChild("ShopText"))

local EquipLoadout = Packet("EquipLoadout")
local PromptProduct = Packet("PromptProduct")

local LEVEL_REWARDS_PANEL = "LevelRewards"
local SHOP_PANEL = "Shop"
local WHITE = Color3.new(1, 1, 1)

-- Equip: owned, put it on. Robux: buy it here. Level: unlocks with level. Shop: dropped by a crate in the shop.
export type ActionKind = "Equip" | "Robux" | "Level" | "Shop"

-- One crate that can drop the item, bought right from the panel. `price` is the bare number.
export type CrateOffer = { name: string, price: string, robux: boolean, run: () -> () }

export type Info = {
	subtitle: string,
	blurb: string,
	detail: string,
	stats: { WeaponView.Stat }?,
	-- The same stats a level up, for a weapon that can still level.
	nextStats: { WeaponView.Stat }?,
	-- An unlocked weapon's level, which shows its level chip, track and XP row.
	level: number?,
	-- The big button's label, shown only when `onAction` gives it something to do.
	action: string?,
	actionKind: ActionKind?,
	onAction: (() -> ())?,
	crate: CrateOffer?,
}

export type Entry = {
	id: string,
	name: string,
	status: string,
	color: Color3,
	dimmed: boolean,
	image: string?,
	model: string?,
	glyph: string?,
	glyphColor: Color3?,
	info: Info,
}

type Action = { label: string?, kind: ActionKind?, run: (() -> ())? }

local WeaponsPanelEntries = {}

local function levelOf(id: string): number
	return Loader.WeaponLevelsController:GetLevel(id)
end

local function xpOf(id: string): number
	return Loader.WeaponLevelsController:GetXp(id)
end

-- The shop's navigation is optional: an older shop only knows its crates.
local function openShopOn(kind: string, id: string)
	local shop = Loader.LobbyShopController
	if shop and shop.ShowItem then
		shop:ShowItem(kind, id)
	elseif shop and shop.ShowCrates then
		shop:ShowCrates()
	else
		LobbyPanels.Open(SHOP_PANEL)
	end
end

local function levelAction(level: number): Action
	return {
		label = `UNLOCK AT LV {level}`,
		kind = "Level",
		run = function()
			LobbyPanels.Open(LEVEL_REWARDS_PANEL)
		end,
	}
end

local function shopAction(kind: string, id: string): Action
	return {
		label = "GET",
		kind = "Shop",
		run = function()
			openShopOn(kind, id)
		end,
	}
end

local function robuxAction(price: number, buy: () -> ()): Action
	return { label = `BUY {Format.Robux(price)}`, kind = "Robux", run = buy }
end

local function dropsIt(crate: CrateConfig.Crate, kind: string, id: string): boolean
	for _, drop in crate.drops do
		if drop.kind == kind and drop.id == id then
			return true
		end
	end
	return false
end

-- A Robux crate is offered over a Medal one when both drop the item; the Medal crate is the shop's free path.
function WeaponsPanelEntries.CrateOffer(kind: string, id: string): CrateOffer?
	local best: CrateConfig.Crate? = nil
	for _, crate in CrateConfig.Crates do
		local pack = crate.packs[1]
		if not crate.enabled or not pack or not dropsIt(crate, kind, id) then
			continue
		end
		local robux = pack.robux ~= nil
		if not best or (robux and not (best :: CrateConfig.Crate).packs[1].robux) then
			best = crate
		end
	end
	local crate = best
	if not crate then
		return nil
	end
	local pack = crate.packs[1]
	local price = if pack.robux and pack.product
		then ShopText.RobuxPrice(pack.product, pack.robux)
		else pack.medals or 0
	return {
		name = string.upper(crate.name),
		price = Format.Comma(price),
		robux = pack.robux ~= nil,
		run = function()
			local shop = Loader.LobbyShopController
			if shop and shop.BuyCrate then
				shop:BuyCrate(crate.id)
			else
				openShopOn("Crate", crate.id)
			end
		end,
	}
end

local function equipAction(kind: string, id: string): Action
	return {
		label = "EQUIP",
		kind = "Equip",
		run = function()
			EquipLoadout:Fire({ kind = kind, id = id })
		end,
	}
end

local function isUnlocked(id: string): boolean
	local weapon = WeaponConfig.Weapons[id]
	if weapon == nil then
		return false
	end
	return (not weapon.paid and weapon.unlockLevel <= ArenaArsenal.level) or ArenaArsenal.unlocked[id] == true
end

function WeaponsPanelEntries.Weapons(): ({ Entry }, string)
	local list: { Entry } = {}
	local unlockedCount = 0
	for _, id in ArenaArsenal.Ordered() do
		local weapon = WeaponConfig.Weapons[id]
		local unlocked = isUnlocked(id)
		local level = levelOf(id)
		local icon = ImagesConfig.Weapon(id)
		if unlocked then
			unlockedCount += 1
		end
		local lockedTag = if weapon.paid then "WAR CRATE" else `UNLOCK LV {weapon.unlockLevel}`
		local product = PremiumShopConfig.WeaponProducts[id]
		local lockedDetail = if not weapon.paid then `REACH LEVEL {weapon.unlockLevel}`
			elseif product then "BUY OR WIN FROM WAR CRATES"
			else "WIN IT FROM WAR CRATES"
		local action: Action = if unlocked
			then {}
			elseif weapon.paid and product then robuxAction(ShopText.RobuxPrice(product.Product, product.Robux), function()
				PromptProduct:Fire({ kind = "weapon", id = id })
			end)
			elseif weapon.paid then shopAction("Weapon", id)
			else levelAction(weapon.unlockLevel)
		local needed = WeaponLevel.XpForNext(level)
		local ready = needed ~= nil and xpOf(id) >= needed
		table.insert(list, {
			id = id,
			name = weapon.name,
			status = if not unlocked then lockedTag
				elseif ready then "READY!"
				else `LV {level}/{WeaponUpgradeConfig.MaxLevel}`,
			color = ArenaArsenal.RarityColor(id),
			dimmed = not unlocked,
			image = if icon ~= "" then icon else nil,
			model = id,
			info = {
				subtitle = string.upper(weapon.rarity),
				blurb = weapon.blurb,
				detail = if unlocked then `LEVEL {level} OF {WeaponUpgradeConfig.MaxLevel}` else lockedDetail,
				stats = WeaponView.Stats(weapon, level),
				nextStats = if unlocked and needed then WeaponView.Stats(weapon, level + 1) else nil,
				level = if unlocked then level else nil,
				action = action.label,
				actionKind = action.kind,
				onAction = action.run,
				crate = if unlocked then nil else WeaponsPanelEntries.CrateOffer("Weapon", id),
			},
		})
	end
	local order: { [string]: number } = {}
	for index, entry in list do
		order[entry.id] = index
	end
	table.sort(list, function(a, b)
		if a.dimmed ~= b.dimmed then
			return not a.dimmed
		end
		return order[a.id] < order[b.id]
	end)
	return list, `{unlockedCount}/{#list} WEAPONS`
end

local function explosionState(cosmetics: { [string]: any }, id: string, free: boolean): (boolean, boolean)
	local rows = cosmetics.explosions
	if type(rows) == "table" then
		for _, row in rows do
			if type(row) == "table" and row.id == id then
				return row.owned == true, row.equipped == true
			end
		end
	end
	local equipped = cosmetics.equippedExplosion or ExplosionConfig.Default
	return free, id == equipped
end

function WeaponsPanelEntries.Explosions(cosmetics: { [string]: any }): ({ Entry }, string)
	local list: { Entry } = {}
	local ownedCount = 0
	for _, explosion in ExplosionConfig.Explosions do
		local id = explosion.id
		local owned, equipped = explosionState(cosmetics, id, explosion.free)
		if owned then
			ownedCount += 1
		end
		local glyph, glyphColor = CardKit.BlastGlyphs(id)
		local icon = ImagesConfig.Explosion(id)
		local unlockLevel = explosion.unlockLevel
		local product = PremiumShopConfig.ExplosionProducts[id]
		local lockedDetail = if unlockLevel then `REACH LEVEL {unlockLevel}`
			elseif product then "BUY OR WIN FROM BLAST CRATES"
			else "WIN IT FROM BLAST CRATES"
		local lockedTag = if unlockLevel then `UNLOCK LV {unlockLevel}` else "BLAST CRATE"
		local action: Action = if equipped
			then {}
			elseif owned then equipAction("Explosion", id)
			elseif unlockLevel then levelAction(unlockLevel)
			elseif product then robuxAction(ShopText.RobuxPrice(product.Product, product.Robux), function()
				PromptProduct:Fire({ kind = "explosion", id = id })
			end)
			else shopAction("Explosion", id)
		table.insert(list, {
			id = id,
			name = explosion.name,
			status = if equipped then "EQUIPPED" elseif owned then "OWNED" else lockedTag,
			color = SkinConfig.TierColors[explosion.tier] or WHITE,
			dimmed = not owned,
			image = if icon ~= "" then icon else nil,
			glyph = if icon == "" and glyph ~= "" then glyph else nil,
			glyphColor = glyphColor,
			info = {
				subtitle = string.upper(explosion.tier),
				blurb = explosion.description,
				detail = if equipped then "EQUIPPED" elseif owned then "OWNED" else lockedDetail,
				action = action.label,
				actionKind = action.kind,
				onAction = action.run,
				crate = if owned then nil else WeaponsPanelEntries.CrateOffer("Explosion", id),
			},
		})
	end
	return list, `{ownedCount}/{#list} EXPLOSIONS`
end

-- Tanks differ only by skin. A paid skin the player lacks is bought for Robux right here.
local function tankAction(id: string, unlockLevel: number?, price: number?): (Action, string, string)
	if price then
		local buy: Action = {
			label = `BUY {Format.Robux(price)}`,
			kind = "Robux",
			run = function()
				PromptProduct:Fire({ kind = "skin", id = id })
			end,
		}
		return buy, "BUY OR WIN FROM SKIN CRATES", Format.Robux(price)
	elseif unlockLevel then
		return levelAction(unlockLevel), `REACH LEVEL {unlockLevel}`, `UNLOCK LV {unlockLevel}`
	end
	return shopAction("Skin", id), "WIN IT FROM SKIN CRATES", "SKIN CRATE"
end

function WeaponsPanelEntries.Tanks(cosmetics: { [string]: any }): ({ Entry }, string)
	local owns: { [string]: boolean } = {}
	for _, row in if type(cosmetics.skins) == "table" then cosmetics.skins else {} do
		if type(row) == "table" and type(row.id) == "string" then
			owns[row.id] = row.owned == true
		end
	end
	local list: { Entry } = {}
	local ownedCount = 0
	for _, skin in SkinConfig.Skins do
		local id = skin.id
		local owned = owns[id] == true
		local equipped = owned and cosmetics.equippedSkin == id
		local tier = string.upper(skin.tier)
		local action: Action, detail: string, status: string
		if equipped then
			action, detail, status = {}, "EQUIPPED", tier
		elseif owned then
			action, detail, status = equipAction("Skin", id), "OWNED", tier
		else
			local product = PremiumShopConfig.SkinProducts[id]
			local tierInfo = if product then PremiumShopConfig.SkinTiers[product.Tier] else nil
			local price = if product
				then ShopText.RobuxPrice(product.Product, if tierInfo then tierInfo.Robux else 0)
				else nil
			action, detail, status = tankAction(id, skin.unlockLevel, price)
		end
		if owned then
			ownedCount += 1
		end
		local image = ImagesConfig.Skin(id)
		table.insert(list, {
			id = id,
			name = skin.name,
			status = status,
			color = SkinConfig.TierColors[skin.tier] or WHITE,
			dimmed = not owned,
			image = if image ~= "" then image else nil,
			info = {
				subtitle = tier,
				blurb = if skin.extra then `{skin.description} {skin.extra}` else skin.description,
				detail = detail,
				action = action.label,
				actionKind = action.kind,
				onAction = action.run,
				crate = if owned then nil else WeaponsPanelEntries.CrateOffer("Skin", id),
			},
		})
	end
	return list, `{ownedCount}/{#list} TANKS`
end

function WeaponsPanelEntries.Emotes(): ({ Entry }, string)
	local list: { Entry } = {}
	for _, sticker in StickerConfig.List do
		table.insert(list, {
			id = sticker.id,
			name = sticker.name,
			status = "OWNED",
			color = WeaponConfig.Rarities[1].color,
			dimmed = false,
			image = sticker.image,
			info = {
				subtitle = "EMOTE",
				blurb = sticker.blurb,
				detail = "OWNED",
			},
		})
	end
	return list, `{#list} EMOTES`
end

return WeaponsPanelEntries
