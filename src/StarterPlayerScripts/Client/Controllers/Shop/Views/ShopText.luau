--!strict
local MarketplaceService = game:GetService("MarketplaceService")

local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local DevProducts = require("@game/ReplicatedStorage/Shared/Config/Economy/DevProducts")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")

local REASONS: { [string]: string } = {
	ComingSoon = "Coming soon!",
	NotOwned = "You don't have that item.",
	NeedKeys = "You need more keys.",
	NeedMedals = "You need more medals.",
	NotAllowed = "Crates are not available for your account.",
	TooFast = "Slow down a little.",
	UnknownItem = "Unknown item.",
	Owned = "You already own that.",
	Locked = "That is still locked.",
	CannotAfford = "Not enough medals.",
	NotLoaded = "Still loading, try again.",
	WrongSlot = "That can't go there.",
}

local ShopText = {}

local prices: { [number]: number } = {}
local fetching: { [number]: boolean } = {}
local priceListeners: { () -> () } = {}

function ShopText.OnPricesChanged(callback: () -> ())
	table.insert(priceListeners, callback)
end

local function fetchPrice(id: number)
	fetching[id] = true
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(id, Enum.InfoType.Product)
		end)
		if ok and type(info) == "table" and type(info.PriceInRobux) == "number" then
			prices[id] = info.PriceInRobux
			for _, callback in priceListeners do
				task.spawn(callback)
			end
		end
	end)
end

-- The Marketplace price once known, the config target price until then or while the id is 0.
function ShopText.RobuxPrice(productKey: string, fallback: number): number
	local id = DevProducts.Pending[productKey] or 0
	if id > 0 then
		local known = prices[id]
		if known then
			return known
		end
		if not fetching[id] then
			fetchPrice(id)
		end
	end
	return fallback
end

function ShopText.Robux(productKey: string, fallback: number): string
	return Format.Robux(ShopText.RobuxPrice(productKey, fallback))
end

-- The bare amount, for a price label that already sits beside the Robux icon.
function ShopText.RobuxAmount(productKey: string, fallback: number): string
	return Format.Comma(ShopText.RobuxPrice(productKey, fallback))
end

function ShopText.Percent(value: number): string
	return string.format("%.2f%%", value)
end

function ShopText.OddsLine(drops: { CrateConfig.Drop }): string
	local odds = CrateConfig.Odds(drops)
	local parts = {}
	for index, drop in drops do
		table.insert(parts, `{drop.name} {ShopText.Percent(odds[index])}`)
	end
	return table.concat(parts, "  ·  ")
end

function ShopText.DropName(id: string): string
	for _, crate in CrateConfig.Crates do
		for _, drop in crate.drops do
			if drop.id == id then
				return drop.name
			end
		end
	end
	local item = CrateConfig.Items[id]
	local sticker = StickerConfig.Get(id)
	return if item then item.name elseif sticker then sticker.name else id
end

function ShopText.SourceName(id: string): string
	if id == CrateConfig.Starter.id then
		return CrateConfig.Starter.name
	end
	local crate = CrateConfig.Crates[id]
	return if crate then crate.name else ShopText.DropName(id)
end

function ShopText.Reward(reward: { [string]: any }): string
	local kind, id = tostring(reward.kind), tostring(reward.id)
	local amount = tonumber(reward.amount) or 0
	if kind == "Skin" then
		return `{ShopText.DropName(id)} skin!`
	elseif kind == "Explosion" then
		return `{ShopText.DropName(id)} explosion!`
	elseif kind == "Sticker" then
		return `{ShopText.DropName(id)} sticker!`
	elseif kind == "Weapon" then
		local weapon = WeaponConfig.Weapons[id]
		return `{if weapon then weapon.name else id} weapon!`
	elseif kind == "WeaponXp" then
		local weapon = WeaponConfig.Weapons[id]
		return `+{Format.Comma(amount)} XP for {if weapon then weapon.name else id}`
	elseif kind == "Medals" and reward.duplicate == true then
		return `+{Format.Comma(amount)} Medals (duplicate {ShopText.DropName(id)})`
	elseif kind == "Item" then
		return `{amount} x {ShopText.DropName(id)}`
	elseif kind == "CoinBoost" then
		return `{RewardsConfig.CoinBoost.Multiplier}x Medals for {math.floor(amount / 60)} min`
	elseif kind == "XpBoost" then
		local text = `{RewardsConfig.XpBoost.Multiplier}x XP for {math.floor(amount / 60)} min`
		return if reward.duplicate == true then `{text} (duplicate {ShopText.DropName(id)})` else text
	end
	return `+{Format.Comma(amount)} {kind}`
end

function ShopText.Reason(reason: any): string
	return REASONS[tostring(reason)] or "That didn't work."
end

return ShopText
