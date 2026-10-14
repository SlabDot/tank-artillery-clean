--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local LevelConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/LevelConfig")
local PremiumShopConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/PremiumShopConfig")
local SubscriptionConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/SubscriptionConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local FixedPrize = require("@game/ReplicatedStorage/Shared/Util/Data/FixedPrize")
local CardKit = require("../../Lobby/CardKit")
local ShopKit = require("./ShopKit")
local ShopText = require("./ShopText")

local PromptProduct = Packet("PromptProduct")
local PromptGamepass = Packet("PromptGamepass")

local BUNDLE_SLOTS = 6
-- When the limited Starter Pack offer ends (0 once it is over or bought), set by MonetizationService.
local STARTER_ATTRIBUTE = "StarterOfferEndsAt"
local CLUB_ATTRIBUTE = "ClubMember"

type State = ShopKit.State
-- icon is an image id, or an `Icon_<key>` attribute name on the card's `rewards` row.
type OfferReward = { icon: string, label: string, count: string }

local child, setText = ShopKit.Child, ShopKit.SetText

local ShopOffers = {}

local function bundleOrder(a: string, b: string): boolean
	return PremiumShopConfig.MedalBundles[a].Order < PremiumShopConfig.MedalBundles[b].Order
end

-- The authored medal bundle cards that are showing, in bundle order.
function ShopOffers.Bundles(scroll: Instance): { GuiObject }
	local list = {}
	for index = 1, BUNDLE_SLOTS do
		local card = scroll:FindFirstChild(`bundle_{index}`, true)
		if card and card:IsA("GuiObject") and card.Visible then
			table.insert(list, card)
		end
	end
	return list
end

function ShopOffers.PaintBundles(state: State)
	local ids = {}
	for id in PremiumShopConfig.MedalBundles do
		table.insert(ids, id)
	end
	table.sort(ids, bundleOrder)
	for index = 1, BUNDLE_SLOTS do
		local card = state.scroll:FindFirstChild(`bundle_{index}`, true)
		if not card or not card:IsA("GuiObject") then
			continue
		end
		local id = ids[index]
		card.Visible = id ~= nil
		if not id then
			continue
		end
		local bundle = PremiumShopConfig.MedalBundles[id]
		for _, label in { "name_text", "name_shadow" } do
			setText(child(card, label), string.upper(bundle.Name))
		end
		for _, label in { "amount_text", "amount_shadow" } do
			setText(child(card, label), Format.Comma(bundle.Medals))
		end
		local button = child(card, "buy_button")
		setText(child(button, "price_text"), ShopText.RobuxAmount(bundle.Product, bundle.Robux))
		ShopKit.ConnectCard(state, card, button, function()
			PromptProduct:Fire({ kind = "medals", id = id })
		end)
	end
end

local function fillOffer(
	state: State,
	card: Instance,
	name: string,
	rewards: { OfferReward },
	price: string,
	onBuy: (() -> ())?
)
	local plate = child(card, "name_label")
	for _, label in { "name_text", "name_shadow" } do
		setText(child(plate, label), string.upper(name))
	end
	local row = child(card, "rewards")
	for index, tile in ShopKit.Named(row, "reward_tile") do
		local reward = rewards[index]
		tile.Visible = reward ~= nil
		if not reward then
			continue
		end
		local own = ImagesConfig.Reward(reward.icon)
		local image = if own ~= "" then own else row:GetAttribute(`Icon_{reward.icon}`)
		CardKit.Picture(child(tile, "reward_icon"), if type(image) == "string" then image else reward.icon)
		setText(child(tile, "reward_label"), reward.label)
		for _, label in { "count_text", "count_shadow" } do
			setText(child(tile, label), reward.count)
		end
	end
	local button = child(card, "buy_button")
	setText(child(button, "price_text"), price)
	ShopKit.Show(child(button, "coin_icon"), tonumber((string.gsub(price, ",", ""))) ~= nil)
	ShopKit.Dim(button, onBuy == nil)
	if onBuy then
		ShopKit.ConnectCard(state, card, button, onBuy)
	end
end

-- How many Club crates the whole level road holds.
local function levelRoadCrates(): number
	return LevelConfig.MaxLevel // SubscriptionConfig.RoadEvery
end

local function ownsPass(key: string): boolean
	local data = Players.LocalPlayer:FindFirstChild("PlayerData")
	local passes = data and data:FindFirstChild("GamePasses")
	local value = passes and passes:FindFirstChild(key)
	return value ~= nil and value:IsA("BoolValue") and value.Value
end

function ShopOffers.PaintGamepasses(state: State)
	local cards = ShopKit.Named(child(state.scroll, "gamepasses"), "offer_card")
	local vip = PremiumShopConfig.GamePasses.VIP
	if cards[1] then
		local owned = ownsPass(vip.DataKey)
		local selling = vip.Id > 0 and not owned
		-- The VIP panel shows everything the pass gives before the prompt, when it is there.
		local buy = function()
			local panel = Loader.VipPanelController
			if panel and panel.Show then
				panel:Show()
			else
				PromptGamepass:Fire({ key = "VIP" })
			end
		end
		local price = if owned then "OWNED" else Format.Comma(vip.Robux)
		local rewards: { OfferReward } = {
			{ icon = ImagesConfig.Skin(vip.Skin), label = "Skin!", count = "x1" },
			{ icon = "Medals", label = "Medals!", count = `{vip.CurrencyMultiplier}x` },
			{ icon = "Tag", label = "Chat Tag!", count = "VIP" },
		}
		fillOffer(state, cards[1], vip.Display.Name, rewards, price, if selling then buy else nil)
		CardKit.SkinIcon(child(cards[1], "offer_art"), vip.Skin)
	end
	local starter = PremiumShopConfig.Products.StarterPack
	local player = Players.LocalPlayer
	local function starterOpen(): boolean
		local endsAt = player:GetAttribute(STARTER_ATTRIBUTE)
		return type(endsAt) == "number" and endsAt > os.time()
	end
	-- Tank Club takes the Starter Pack's place once that offer is over or bought.
	local club = cards[3]
	local function placeOffers()
		local open = starter ~= nil and starterOpen()
		if cards[2] then
			cards[2].Visible = open
		end
		if club then
			club.Visible = not open and SubscriptionConfig.IsLive()
		end
	end
	placeOffers()
	state.cards:Add(player:GetAttributeChangedSignal(STARTER_ATTRIBUTE):Connect(placeOffers), "Disconnect")
	if club then
		local function paintClub()
			local member = player:GetAttribute(CLUB_ATTRIBUTE) == true
			-- Tank Club includes VIP (VipPerksService), which leads; the daily Medals are left to the VIP panel.
			local rewards: { OfferReward } = {
				{ icon = "Tag", label = "VIP!", count = "INCLUDED" },
				{ icon = "Rewards", label = "Rewards!", count = `x{SubscriptionConfig.LevelRewardTimes}` },
				{ icon = "Crate", label = "Crates!", count = `x{levelRoadCrates()}` },
			}
			fillOffer(state, club, "Tank Club", rewards, if member then "MEMBER" else "JOIN", if member then nil else function()
				local panel = Loader.VipPanelController
				if panel and panel.Show then
					panel:Show()
				end
			end)
		end
		paintClub()
		state.cards:Add(player:GetAttributeChangedSignal(CLUB_ATTRIBUTE):Connect(paintClub), "Disconnect")
	end
	if cards[2] and starter and cards[2].Visible then
		local rewards: { OfferReward } = { { icon = "Medals", label = "Medals!", count = Format.Comma(starter.Grant.Medals) } }
		for key, count in starter.Grant.Items do
			local itemId = tostring(key)
			local item = CrateConfig.Items[itemId]
			-- Where paid random items are restricted the item is paid as a named prize, shown here before the buy.
			local fixed = FixedPrize.Read(player, itemId)
			local name = if fixed then fixed.label elseif item then item.name else itemId
			table.insert(rewards, { icon = if fixed then fixed.image else itemId, label = `{name}!`, count = `x{count}` })
		end
		local weapon = starter.Grant.Weapon and WeaponConfig.Weapons[starter.Grant.Weapon]
		if weapon then
			table.insert(rewards, { icon = ImagesConfig.Weapon(weapon.id), label = "Weapon!", count = "x1" })
		end
		CardKit.Picture(child(cards[2], "offer_art_weapon"), if weapon then ImagesConfig.Weapon(weapon.id) else "")
		local price = ShopText.RobuxAmount("StarterPack", starter.Robux or 0)
		fillOffer(state, cards[2], "Starter Pack", rewards, price, function()
			PromptProduct:Fire({ key = "StarterPack" })
		end)
	end
end

return ShopOffers
