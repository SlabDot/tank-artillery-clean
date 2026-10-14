--!strict

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local PremiumShopConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/PremiumShopConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local ShopText = require("./ShopText")

local PromptProduct = Packet("PromptProduct")
local OpenCrate = Packet("OpenCrate")

local Colors = UiTheme.Colors

local CRATE_CARD_HEIGHT = 140

local ShopPremiumView = {}

local function sortedKeys<T>(map: { [string]: T }, orderOf: (T) -> number): { string }
	local keys = {}
	for key in map do
		table.insert(keys, key)
	end
	table.sort(keys, function(a, b)
		return orderOf(map[a]) < orderOf(map[b])
	end)
	return keys
end

local function crateOrder(crate: CrateConfig.Crate): number
	return crate.order
end

local function skinOrder(skin: PremiumShopConfig.SkinProduct): number
	return skin.Order
end

local function bundleOrder(bundle: PremiumShopConfig.MedalBundle): number
	return bundle.Order
end

local function crateCard(list: ScrollingFrame, crate: CrateConfig.Crate, order: number)
	local card = UiTheme.Card(list, UDim2.new(1, 0, 0, CRATE_CARD_HEIGHT), nil, crate.id)
	card.LayoutOrder = order
	UiTheme.Label(card, {
		text = crate.name,
		size = UDim2.new(1, -24, 0, 26),
		position = UDim2.fromOffset(12, 6),
		textSize = 20,
		font = UiTheme.TitleFont,
		color = Colors.Accent,
		align = Enum.TextXAlignment.Left,
	})
	UiTheme.Label(card, {
		text = `Odds: {ShopText.OddsLine(crate.drops)}`,
		size = UDim2.new(1, -24, 0, 36),
		position = UDim2.fromOffset(12, 32),
		textSize = 13,
		font = UiTheme.BodyFont,
		color = Colors.Text,
		align = Enum.TextXAlignment.Left,
		valign = Enum.TextYAlignment.Top,
		wrap = true,
	})
	UiTheme.Label(card, {
		text = "Opens instantly. A duplicate turns into Medals.",
		size = UDim2.new(1, -24, 0, 16),
		position = UDim2.fromOffset(12, 70),
		textSize = 12,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	local row = UiTheme.Frame(card, UDim2.new(1, -24, 0, 42), UDim2.fromOffset(12, 90), nil, "Packs")
	row.BackgroundTransparency = 1
	UiTheme.New("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
	}, row)
	-- Medal packs first: the free side of the crate, then the Robux packs.
	local ordered = {}
	for _, pack in crate.packs do
		if pack.medals then
			table.insert(ordered, pack)
		end
	end
	for _, pack in crate.packs do
		if pack.product then
			table.insert(ordered, pack)
		end
	end
	for index, pack in ordered do
		local medals = pack.medals
		UiTheme.Button(row, {
			name = if medals then `MedalPack{pack.count}` else `Pack{pack.count}`,
			text = if medals
				then `x{pack.count}  {Format.Comma(medals)} Medals`
				else `x{pack.count}  {ShopText.Robux(pack.product :: string, pack.robux or 0)}`,
			color = if medals then Colors.Accent else Colors.Good,
			size = UDim2.new(1 / #ordered, -8, 1, 0),
			textSize = 13,
			layoutOrder = index,
			onClick = function()
				if medals then
					local reveal = Loader.RewardRevealController
					if reveal and not reveal:TryOpen() then
						return
					end
					OpenCrate:Fire({ crateId = crate.id, count = pack.count, medals = true })
				else
					PromptProduct:Fire({ kind = "crate", crateId = crate.id, count = pack.count })
				end
			end,
		})
	end
end

function ShopPremiumView.Crates(list: ScrollingFrame, premium: { [string]: any }?)
	if not premium then
		UiTheme.Row(list, { title = "Loading crates...", layoutOrder = 1 })
		return
	end
	if premium.paidRandomAllowed ~= true then
		UiTheme.Row(list, {
			title = "Crates are unavailable",
			detail = "Crates can't be bought on your account. Skins and Medals still can.",
			accent = Colors.Neutral,
			layoutOrder = 1,
		})
		return
	end
	for index, crateId in sortedKeys(CrateConfig.Crates, crateOrder) do
		local crate = CrateConfig.Crates[crateId]
		if crate.enabled then
			crateCard(list, crate, index)
		end
	end
end

function ShopPremiumView.Skins(list: ScrollingFrame, premium: { [string]: any }?)
	if premium and premium.paidRandomAllowed == true then
		UiTheme.Row(list, {
			title = "Win skins from the Skin Crate",
			detail = "Skins are sold outright only where crates are unavailable.",
			accent = Colors.Neutral,
			layoutOrder = 1,
		})
		return
	end
	local owned = if premium and type(premium.ownedSkins) == "table" then premium.ownedSkins else {}
	for index, skinId in sortedKeys(PremiumShopConfig.SkinProducts, skinOrder) do
		local skin = PremiumShopConfig.SkinProducts[skinId]
		local tier = PremiumShopConfig.SkinTiers[skin.Tier]
		local options: UiTheme.RowOptions = {
			title = skin.Name,
			detail = if tier then `{tier.Name} skin` else "Skin",
			accent = Colors.Blue,
			layoutOrder = index,
		}
		if owned[skinId] == true then
			options.badge = "Owned"
		else
			options.action = {
				text = ShopText.Robux(skin.Product, if tier then tier.Robux else 0),
				color = Colors.Good,
				onClick = function()
					PromptProduct:Fire({ kind = "skin", id = skinId })
				end,
			}
		end
		UiTheme.Row(list, options)
	end
end

function ShopPremiumView.Medals(list: ScrollingFrame, medals: number)
	UiTheme.Row(list, {
		title = `You have {Format.Comma(medals)} Medals`,
		detail = "Medals also come from duplicate crate rewards.",
		accent = Colors.Accent,
		layoutOrder = 0,
	})
	for index, bundleId in sortedKeys(PremiumShopConfig.MedalBundles, bundleOrder) do
		local bundle = PremiumShopConfig.MedalBundles[bundleId]
		UiTheme.Row(list, {
			title = bundle.Name,
			detail = `{Format.Comma(bundle.Medals)} Medals`,
			accent = Colors.Accent,
			layoutOrder = index,
			action = {
				text = ShopText.Robux(bundle.Product, bundle.Robux),
				color = Colors.Good,
				onClick = function()
					PromptProduct:Fire({ kind = "medals", id = bundleId })
				end,
			},
		})
	end
end

return ShopPremiumView
