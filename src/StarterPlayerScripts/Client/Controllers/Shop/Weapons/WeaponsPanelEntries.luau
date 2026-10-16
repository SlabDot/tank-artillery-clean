--!strict
-- The Weapons panel's cards for each tab, and what its big button does for each: EQUIP an owned item, BUY one sold
-- for Robux, UNLOCK AT LV n (opens Level Rewards) for a level unlock, or GET (opens the shop on it) for a crate drop.
-- An item a crate can drop also offers that crate on a second button. An account that can't buy crates
-- (PolicyService) sees no crates: a crate drop is bought outright for Medals instead (see lockedPlan).
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local PremiumShopConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/PremiumShopConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local MedalPrice = require("@game/ReplicatedStorage/Shared/Util/Data/MedalPrice")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")
local CardKit = require("../../Lobby/CardKit")
local LobbyPanels = require("../../Lobby/LobbyPanels")
local ArenaArsenal = require("../../Arena/View/ArenaArsenal")
local WeaponView = require("./WeaponView")
local ShopText = require("../Views/ShopText")

local EquipLoadout = Packet("EquipLoadout")
local PromptProduct = Packet("PromptProduct")

local LEVEL_REWARDS_PANEL = "LevelRewards"
local SHOP_PANEL = "Shop"
local WHITE = Color3.new(1, 1, 1)
local POLICY_ATTRIBUTE = "PaidRandomAllowed"
local CRATE_WORDS: { [string]: string } = { Weapon = "WAR", Explosion = "BLAST", Skin = "SKIN" }

-- Equip: owned, put it on. Robux: buy it here. Medals: buy it outright (no crates). Level: unlocks with level.
-- Shop: dropped by a crate in the shop.
export type ActionKind = "Equip" | "Robux" | "Medals" | "Level" | "Shop"

-- The second button: a crate that can drop the item, or (with no crates) the item's other price. `price` is the bare
-- number; `icon` says whether the button shows the crate or its currency, and `image` is that crate's own art.
export type CrateOffer = {
	name: string,
	price: string,
	robux: boolean,
	icon: ("Crate" | "Currency")?,
	image: string?,
	run: () -> (),
}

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
	return { label = `BUY {Format.Comma(price)}`, kind = "Robux", run = buy }
end

-- Until the server has answered, crates stay hidden: showing one where it isn't allowed is the worse mistake.
function WeaponsPanelEntries.CratesAllowed(): boolean
	return Players.LocalPlayer:GetAttribute(POLICY_ATTRIBUTE) == true
end

local function buyWithMedals(kind: string, id: string, price: number)
	local shop = Loader.LobbyShopController
	if shop and shop.BuyWithMedals then
		shop:BuyWithMedals(kind, id, price)
	end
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
	if not WeaponsPanelEntries.CratesAllowed() then
		return nil
	end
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
	-- The button shows the crate's picture, so a long name drops the word; a one-word name keeps it.
	local full = string.upper(crate.name)
	local short = string.gsub(full, " CRATE$", "")
	local name = if string.find(short, " ", 1, true) then short else full
	local image = ImagesConfig.Crate(crate.id)
	return {
		name = name,
		price = Format.Comma(price),
		robux = pack.robux ~= nil,
		image = if image ~= "" then image else nil,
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

type Plan = { action: Action, offer: CrateOffer?, detail: string, tag: string }

-- What a locked item's buttons and text say. With crates: its level or GET, and the crate on the second button (Robux
-- items are bought outright only without crates). Without: a crate-only item's big button buys it for Medals (a Robux price moves to the second
-- button), and a level unlock can be bought early for Medals on the second button.
local function lockedPlan(kind: string, id: string, unlockLevel: number?, robuxPrice: number?, buyRobux: () -> ()): Plan
	local word = CRATE_WORDS[kind] or ""
	if WeaponsPanelEntries.CratesAllowed() then
		local offer = WeaponsPanelEntries.CrateOffer(kind, id)
		-- A crate-only item's crate button already gets it; a GET beside it would only repeat that.
		local action = if unlockLevel then levelAction(unlockLevel)
			elseif offer then {}
			else shopAction(kind, id)
		return {
			action = action,
			offer = offer,
			detail = if unlockLevel then `REACH LEVEL {unlockLevel}` else `WIN IT FROM {word} CRATES`,
			tag = if unlockLevel then `UNLOCK LV {unlockLevel}` else `{word} CRATE`,
		}
	end
	local medals = MedalPrice.Of(kind, id)
	local function medalRun()
		if medals then
			buyWithMedals(kind, id, medals)
		end
	end
	if unlockLevel then
		local offer: CrateOffer? = if medals
			then { name = "BUY IT NOW", price = Format.Comma(medals), robux = false, icon = "Currency", run = medalRun }
			else nil
		return {
			action = levelAction(unlockLevel),
			offer = offer,
			detail = if medals then `REACH LEVEL {unlockLevel} OR BUY IT NOW` else `REACH LEVEL {unlockLevel}`,
			tag = `UNLOCK LV {unlockLevel}`,
		}
	elseif medals then
		local offer: CrateOffer? = if robuxPrice
			then { name = "BUY WITH ROBUX", price = Format.Comma(robuxPrice), robux = true, icon = "Currency", run = buyRobux }
			else nil
		return {
			action = { label = `BUY {Format.Comma(medals)}`, kind = "Medals", run = medalRun },
			offer = offer,
			detail = if robuxPrice then "BUY WITH MEDALS OR ROBUX" else "BUY WITH MEDALS",
			tag = Format.Comma(medals),
		}
	elseif robuxPrice then
		return { action = robuxAction(robuxPrice, buyRobux), detail = "BUY WITH ROBUX", tag = Format.Robux(robuxPrice) }
	end
	return { action = {}, detail = "COMING SOON", tag = "LOCKED" }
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
		local product = PremiumShopConfig.WeaponProducts[id]
		local plan = lockedPlan(
			"Weapon",
			id,
			if weapon.paid then nil else weapon.unlockLevel,
			if product then ShopText.RobuxPrice(product.Product, product.Robux) else nil,
			function()
				PromptProduct:Fire({ kind = "weapon", id = id })
			end
		)
		local action: Action = if unlocked then {} else plan.action
		local needed = WeaponLevel.XpForNext(level)
		local ready = needed ~= nil and xpOf(id) >= needed
		table.insert(list, {
			id = id,
			name = weapon.name,
			status = if not unlocked then plan.tag
				elseif ready then "READY!"
				else `LV {level}/{WeaponUpgradeConfig.MaxLevel}`,
			color = ArenaArsenal.RarityColor(id),
			dimmed = not unlocked,
			image = if icon ~= "" then icon else nil,
			model = id,
			info = {
				subtitle = string.upper(weapon.rarity),
				blurb = weapon.blurb,
				detail = if unlocked then `LEVEL {level} OF {WeaponUpgradeConfig.MaxLevel}` else plan.detail,
				stats = WeaponView.Stats(weapon, level),
				nextStats = if unlocked and needed then WeaponView.Stats(weapon, level + 1) else nil,
				level = if unlocked then level else nil,
				action = action.label,
				actionKind = action.kind,
				onAction = action.run,
				crate = if unlocked then nil else plan.offer,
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
		local product = PremiumShopConfig.ExplosionProducts[id]
		local plan = lockedPlan(
			"Explosion",
			id,
			explosion.unlockLevel,
			if product then ShopText.RobuxPrice(product.Product, product.Robux) else nil,
			function()
				PromptProduct:Fire({ kind = "explosion", id = id })
			end
		)
		local action: Action = if equipped then {} elseif owned then equipAction("Explosion", id) else plan.action
		table.insert(list, {
			id = id,
			name = explosion.name,
			status = if equipped then "EQUIPPED" elseif owned then "OWNED" else plan.tag,
			color = SkinConfig.TierColors[explosion.tier] or WHITE,
			dimmed = not owned,
			image = if icon ~= "" then icon else nil,
			glyph = if icon == "" and glyph ~= "" then glyph else nil,
			glyphColor = glyphColor,
			info = {
				subtitle = string.upper(explosion.tier),
				blurb = explosion.description,
				detail = if equipped then "EQUIPPED" elseif owned then "OWNED" else plan.detail,
				action = action.label,
				actionKind = action.kind,
				onAction = action.run,
				crate = if owned then nil else plan.offer,
			},
		})
	end
	return list, `{ownedCount}/{#list} EXPLOSIONS`
end

-- Tanks differ only by skin. A paid skin the player lacks is bought for Robux right here.
local function tankPlan(id: string, unlockLevel: number?, price: number?): Plan
	local plan = lockedPlan("Skin", id, if price then nil else unlockLevel, price, function()
		PromptProduct:Fire({ kind = "skin", id = id })
	end)
	return plan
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
		local offer: CrateOffer? = nil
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
			local plan = tankPlan(id, skin.unlockLevel, price)
			action, detail, status, offer = plan.action, plan.detail, plan.tag, plan.offer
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
				crate = offer,
			},
		})
	end
	return list, `{ownedCount}/{#list} TANKS`
end

-- Free stickers are always owned; the rest come from the universal crates (Universal, Rare, Epic, Legendary).
function WeaponsPanelEntries.Emotes(cosmetics: { [string]: any }): ({ Entry }, string)
	local owns: { [string]: boolean } = {}
	for _, row in if type(cosmetics.stickers) == "table" then cosmetics.stickers else {} do
		if type(row) == "table" and type(row.id) == "string" then
			owns[row.id] = row.owned == true
		end
	end
	local list: { Entry } = {}
	local ownedCount = 0
	for _, sticker in StickerConfig.List do
		local owned = sticker.free == true or owns[sticker.id] == true
		if owned then
			ownedCount += 1
		end
		local tier = string.upper(sticker.tier)
		table.insert(list, {
			id = sticker.id,
			name = sticker.name,
			status = tier,
			color = SkinConfig.TierColors[sticker.tier :: any] or WeaponConfig.Rarities[1].color,
			dimmed = not owned,
			image = sticker.image,
			info = {
				subtitle = `{tier} EMOTE`,
				blurb = sticker.blurb,
				detail = if owned then "OWNED" else "FIND IT IN REWARD CRATES",
			},
		})
	end
	return list, `{ownedCount}/{#list} EMOTES`
end

return WeaponsPanelEntries
