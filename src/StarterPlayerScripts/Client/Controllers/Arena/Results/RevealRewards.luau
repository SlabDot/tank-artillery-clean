--!strict
-- What a reveal says about each reward, from config alone: its tier (from the odds it was rolled at, its rarity),
-- its rarity, and its two text lines. No UI: RewardRevealController paints what these return.
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local FirstMatchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FirstMatchConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local ItemRarity = require("@game/ReplicatedStorage/Shared/Util/Data/ItemRarity")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ShopText = require("../../Shop/Views/ShopText")
local Style = require("./RevealStyle")

local GACHA_ID = "CoinGacha"

local RevealRewards = {}

-- An item's own rarity (a weapon's, or a skin's, effect's or sticker's tier): the reveal shows it, so a player sees
-- how good what they rolled is. Common to Mythic map onto the four effect tiers.
local Rarity = {
	TIER = { Common = 1, Uncommon = 1, Rare = 2, Epic = 3, Legendary = 4, Mythic = 4 } :: { [string]: number },
	-- How strongly a crate's own colour shows behind it before it opens (0 none, 1 full).
	CRATE_BACKDROP = 0.55,
}

function Rarity.of(reward: { [string]: any }): string?
	-- A duplicate pays Medals or a boost, but still shows the skin, effect or sticker it was.
	local kind = if reward.duplicate == true then "Any" else tostring(reward.kind)
	return ItemRarity.Of(kind, tostring(reward.id))
end

Rarity.rank = ItemRarity.Rank
Rarity.color = ItemRarity.Color

-- The rarest item among `rewards`, if any has a rarity of its own.
function Rarity.top(rewards: { any }): string?
	local best: string? = nil
	for _, reward in rewards do
		local name = if type(reward) == "table" then Rarity.of(reward) else nil
		if name and (best == nil or Rarity.rank(name) > Rarity.rank(best)) then
			best = name
		end
	end
	return best
end

function RevealRewards.RewardLines(reward: { [string]: any }): (string, string)
	local kind, id = tostring(reward.kind), tostring(reward.id)
	local weapon = WeaponConfig.Weapons[id]
	if kind == "Medals" then
		return "", "MEDALS"
	elseif kind == "XpBoost" then
		return `{math.floor((tonumber(reward.amount) or 0) / 60)} MIN`, `{RewardsConfig.XpBoost.Multiplier}X XP BOOST`
	elseif kind == "Keys" then
		return "", "KEYS"
	elseif kind == "WeaponXp" then
		return "", `{string.upper(if weapon then weapon.name else id)} XP`
	elseif kind == "Weapon" then
		return "NEW!", string.upper(if weapon then weapon.name else id)
	elseif kind == "Skin" or kind == "Explosion" then
		return "NEW!", string.upper(ShopText.DropName(id))
	elseif kind == "Sticker" then
		local sticker = StickerConfig.Get(id)
		return "NEW STICKER!", string.upper(if sticker then sticker.name else id)
	elseif kind == "Item" then
		local item = CrateConfig.Items[id]
		return "", string.upper(if item then item.name else id)
	elseif kind == "Fuel" then
		return `+{tonumber(reward.amount) or 0}`, "MAX FUEL"
	end
	return "", string.upper(kind)
end

local function rollChance(rolls: { RewardsConfig.CoinRoll }, amount: number): number?
	local total = 0
	for _, roll in rolls do
		total += roll.weight
	end
	for _, roll in rolls do
		if roll.amount == amount and total > 0 then
			return roll.weight / total
		end
	end
	return nil
end

local function dropsOf(sourceId: string): { CrateConfig.Drop }?
	local item = CrateConfig.Items[sourceId]
	if item and item.opener == "SkinTicket" then
		local crate = CrateConfig.Crates[CrateConfig.SkinTicketCrate]
		return if crate then crate.drops else nil
	end
	if item then
		return item.drops
	end
	local crate = CrateConfig.Crates[sourceId]
	return if crate then crate.drops else nil
end

-- The reward's share of the roll it came from, so the tier always matches the odds the server rolled.
local function rewardChance(sourceId: string, reward: { [string]: any }): number?
	local amount = tonumber(reward.amount) or 0
	local card = RewardsConfig.PickCards[sourceId]
	if card then
		return rollChance(card.Amounts, amount)
	elseif sourceId == GACHA_ID then
		return rollChance(RewardsConfig.CoinGacha, amount)
	end
	local drops = dropsOf(sourceId)
	if not drops then
		return nil
	end
	local total = CrateConfig.TotalWeight(drops)
	for _, drop in drops do
		local same = drop.id == reward.id or (drop.kind == reward.kind and (drop.amount or 1) == amount)
		if same and total > 0 then
			return drop.weight / total
		end
	end
	return nil
end

function RevealRewards.TierOf(sourceId: string, reward: { [string]: any }): number
	local fixed = FirstMatchConfig.RevealTiers[sourceId]
	if fixed then
		return table.find(Style.TIERS, fixed) or 1
	end
	if sourceId == CrateConfig.Starter.id then
		local name = CrateConfig.Starter.revealTiers[tostring(reward.id)]
		return if name then table.find(Style.TIERS, name) or 1 else 1
	end
	local chance = rewardChance(sourceId, reward)
	local tier = 1
	if chance then
		tier = if chance <= Style.TIER_CHANCE.Legendary
			then 4
			elseif chance <= Style.TIER_CHANCE.Epic then 3
			elseif chance <= Style.TIER_CHANCE.Rare then 2
			else 1
	end
	local rarity = Rarity.of(reward)
	if rarity then
		tier = Rarity.TIER[rarity] or tier
	elseif Style.UNLOCK_KINDS[tostring(reward.kind)] then
		tier = math.max(tier, 3)
	end
	if reward.duplicate == true then
		tier = math.max(1, tier - 1)
	end
	return tier
end

function RevealRewards.TopTier(sourceId: string, rewards: { any }): number
	local tier = 1
	for _, reward in rewards do
		if type(reward) == "table" then
			tier = math.max(tier, RevealRewards.TierOf(sourceId, reward))
		end
	end
	return tier
end

RevealRewards.Rarity = Rarity

return RevealRewards
