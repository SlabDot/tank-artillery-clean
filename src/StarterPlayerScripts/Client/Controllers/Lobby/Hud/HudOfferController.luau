--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local HudOfferConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/HudOfferConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local PremiumShopConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/PremiumShopConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local SubscriptionConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/SubscriptionConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local FixedPrize = require("@game/ReplicatedStorage/Shared/Util/Data/FixedPrize")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local MedalPrice = require("@game/ReplicatedStorage/Shared/Util/Data/MedalPrice")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local ArenaArsenal = require("../../Arena/View/ArenaArsenal")
local ShopText = require("../../Shop/Views/ShopText")
local LobbyPace = require("../LobbyPace")

local PromptProduct = Packet("PromptProduct")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local RequestArsenal = Packet("RequestArsenal")

local GUI_NAME = "LobbyHud"
local CARD_PATH = { "HUD_3", "Container_Right", "offer_slot", "offer_card" }
local STARTER_ATTRIBUTE = "StarterOfferEndsAt"
local POLICY_ATTRIBUTE = "PaidRandomAllowed"
local CLUB_ATTRIBUTE = "ClubMember"
local CLUB_KIND = "Club"
local CENTRED_PRICE_WIDTH = 0.8
local GUIDE_ATTRIBUTE = "LobbyGuide"
local STARTER_KEY = "StarterPack"
local BREATHE = 0.025
local BREATHE_SPEED = 2.4
local BOB = 0.06
local HURRY_COLOR = Color3.fromRGB(255, 70, 60)
local HURRY_TILT = 2
local SWAP_SECONDS = 0.22
local SWAP_TILT = 12
local SHINE_SWEEP_SECONDS = 0.7
local COMPACT_POSITION = "CompactPosition"
local COMPACT_SIZE = "CompactSize"

-- One thing the card can sell. `kind` and `id` say where the shop opens on a tap (no crate is bought blind: its
-- odds show first); the Starter Pack prompts at once.
type Offer = {
	title: string,
	style: string,
	tag: string,
	info: string,
	icon: string,
	backdrop: string,
	tint: Color3,
	price: string,
	robux: boolean,
	kind: string?,
	id: string?,
	was: string?,
	pack: boolean?,
}

-- A part of the card with an authored narrow layout (CompactPosition / CompactSize attributes) for one-item offers.
type Layout = { object: GuiObject, wide: { UDim2 }, compact: { UDim2 } }

type Ui = {
	card: ImageLabel,
	layouts: { Layout },
	pop: UIScale?,
	icon: ImageLabel?,
	bob: UIScale?,
	title: TextLabel?,
	titleShadow: TextLabel?,
	info: TextLabel?,
	tag: TextLabel?,
	button: ImageButton?,
	priceIcon: ImageLabel?,
	price: TextLabel?,
	-- The price label's authored place beside its icon, kept to return to after a centred JOIN.
	priceHome: { Position: UDim2, Size: UDim2 }?,
	shine: UIGradient?,
	contents: GuiObject?,
	was: TextLabel?,
	infoColor: Color3,
}

local HudOfferController = {}

local log = Log.new("HudOfferController")

local janitor = Janitor.new()
local ui: Ui? = nil
local shown: Offer? = nil
local ownedCosmetics: { [string]: boolean } = {}
local featuredIndex = 0
local nextRotate = 0
local nextShine = 0

local function child(parent: Instance?, name: string): Instance?
	return if parent then parent:FindFirstChild(name, true) else nil
end

local function textOf(parent: Instance, name: string): TextLabel?
	local found = parent:FindFirstChild(name)
	return if found and found:IsA("TextLabel") then found else nil
end

local function attribute(name: string): string
	local value = ui and ui.card:GetAttribute(name)
	return if type(value) == "string" then value else ""
end

local function colorAttribute(name: string, fallback: Color3): Color3
	local value = ui and ui.card:GetAttribute(name)
	return if typeof(value) == "Color3" then value else fallback
end

local function starterEndsAt(): number
	local value = Players.LocalPlayer:GetAttribute(STARTER_ATTRIBUTE)
	return if type(value) == "number" and value > os.time() then value else 0
end

local function starterOffer(endsAt: number): Offer
	local starter = PremiumShopConfig.Products.StarterPack
	local robux, was = if starter then starter.Robux or 0 else 0, if starter then starter.OldRobux or 0 else 0
	return {
		title = "STARTER PACK",
		style = "TitleGreen",
		tag = "LIMITED!",
		info = Format.Clock(endsAt - os.time()),
		icon = attribute("Icon_Starter"),
		backdrop = attribute("Backdrop_Starter"),
		tint = Color3.new(1, 1, 1),
		price = ShopText.RobuxAmount(STARTER_KEY, robux),
		robux = true,
		was = if was > robux then Format.Comma(was) else nil,
		pack = true,
	}
end

local function crateOffers(): { Offer }
	local list = {}
	for _, id in HudOfferConfig.Crates do
		local crate = CrateConfig.Crates[id]
		local pack = crate and crate.packs[1]
		if not crate or not crate.enabled or not pack then
			continue
		end
		local robux = pack.robux ~= nil
		table.insert(list, {
			title = string.upper(crate.name),
			style = "TitleGold",
			tag = "FEATURED",
			info = `{#crate.drops} PRIZES`,
			icon = if ImagesConfig.Crate(id) ~= "" then ImagesConfig.Crate(id) else attribute(`Icon_{id}`),
			backdrop = attribute(`Backdrop_{id}`),
			tint = Color3.new(1, 1, 1),
			price = if robux and pack.product
				then ShopText.RobuxAmount(pack.product, pack.robux or 0)
				else Format.Comma(pack.medals or 0),
			robux = robux,
			kind = "Crate",
			id = id,
		})
	end
	return list
end

-- Robux price of a premium item, if it has a product.
local function robuxPrice(kind: string, id: string): string?
	if kind == "Weapon" then
		local product = PremiumShopConfig.WeaponProducts[id]
		return if product then ShopText.RobuxAmount(product.Product, product.Robux) else nil
	elseif kind == "Explosion" then
		local product = PremiumShopConfig.ExplosionProducts[id]
		return if product then ShopText.RobuxAmount(product.Product, product.Robux) else nil
	end
	local product = PremiumShopConfig.SkinProducts[id]
	local tier = if product then PremiumShopConfig.SkinTiers[product.Tier] else nil
	return if product and tier then ShopText.RobuxAmount(product.Product, tier.Robux) else nil
end

local function owned(kind: string, id: string): boolean
	if kind == "Weapon" then
		return ArenaArsenal.unlocked[id] == true
	end
	return ownedCosmetics[`{kind}:{id}`] == true
end

-- For accounts that may not buy crates: what the crates hold, bought outright, among the items not owned yet.
local function itemOffers(): { Offer }
	local list = {}
	for _, kind in { "Weapon", "Skin", "Explosion" } do
		for _, id in MedalPrice.Drops(kind :: MedalPrice.Kind) do
			if owned(kind, id) then
				continue
			end
			local medals = MedalPrice.Of(kind, id)
			local robux = if medals then nil else robuxPrice(kind, id)
			if not medals and not robux then
				continue
			end
			local name, rarity, art = id, "Common", ""
			if kind == "Weapon" then
				local weapon = WeaponConfig.Weapons[id]
				name, rarity, art = if weapon then weapon.name else id, if weapon then weapon.rarity else rarity, ImagesConfig.Weapon(id)
			elseif kind == "Skin" then
				local skin = SkinConfig.Get(id)
				name, rarity, art = if skin then skin.name else id, if skin then skin.tier else rarity, ImagesConfig.Skin(id)
			else
				local explosion = ExplosionConfig.Get(id)
				name, rarity, art = if explosion then explosion.name else id, if explosion then explosion.tier else rarity,
					ImagesConfig.Explosion(id)
			end
			local noun = if kind == "Skin" then "TANK" else string.upper(kind)
			table.insert(list, {
				title = string.upper(name),
				style = TextStyle.ForName(rarity) or "TitleGold",
				tag = "FEATURED",
				info = `{string.upper(rarity)} {noun}`,
				icon = art,
				backdrop = attribute("Backdrop_Item"),
				tint = if kind == "Weapon" then ArenaArsenal.RarityColor(id) else SkinConfig.TierColors[rarity :: any] or Color3.new(1, 1, 1),
				price = medals and Format.Comma(medals) or robux :: string,
				robux = robux ~= nil,
				kind = kind,
				id = id,
			})
		end
	end
	return list
end

-- Non-members see Tank Club among the offers; a tap opens the VIP panel, where it is sold.
local function clubOffer(): Offer
	return {
		title = "TANK CLUB",
		style = "Epic",
		tag = "MONTHLY",
		info = `x{SubscriptionConfig.LevelRewardTimes} + CRATES`,
		icon = attribute("Icon_Club"),
		backdrop = attribute("Backdrop_Club"),
		tint = Color3.new(1, 1, 1),
		price = "JOIN",
		robux = false,
		kind = CLUB_KIND,
	}
end

local function featured(): Offer?
	local list = if Players.LocalPlayer:GetAttribute(POLICY_ATTRIBUTE) == true then crateOffers() else itemOffers()
	if SubscriptionConfig.IsLive() and Players.LocalPlayer:GetAttribute(CLUB_ATTRIBUTE) ~= true then
		table.insert(list, clubOffer())
	end
	if #list == 0 then
		return nil
	end
	featuredIndex = featuredIndex % #list + 1
	return list[featuredIndex]
end

local function setText(label: TextLabel?, value: string)
	if label then
		label.Text = value
	end
end

-- The Starter Pack needs the full width for its three tiles; a crate or item alone would leave the sides empty.
local function applyLayout(view: Ui, compact: boolean)
	for _, layout in view.layouts do
		local chosen = if compact then layout.compact else layout.wide
		layout.object.Position, layout.object.Size = chosen[1], chosen[2]
	end
end

local function paint(offer: Offer)
	local view = ui :: Ui
	shown = offer
	applyLayout(view, offer.pack ~= true)
	view.card.Image = offer.backdrop
	view.card.ImageColor3 = offer.tint
	if view.icon then
		IconArt.Apply(view.icon, offer.icon)
	end
	setText(view.title, offer.title)
	setText(view.titleShadow, offer.title)
	if view.title then
		TextStyle.Apply(view.title, offer.style)
	end
	setText(view.tag, offer.tag)
	setText(view.info, offer.info)
	setText(view.price, offer.price)
	-- The Starter Pack shows what is in it; every other offer shows its one item.
	if view.contents then
		view.contents.Visible = offer.pack == true
	end
	if view.icon then
		view.icon.Visible = offer.pack ~= true or not view.contents
	end
	if view.was then
		view.was.Text = offer.was or ""
		-- The struck-through tag only belongs to an offer with a "was" price; the label alone would leave an empty pill.
		local tag = view.was.Parent
		if tag and tag:IsA("GuiObject") and tag ~= view.button then
			tag.Visible = offer.was ~= nil
		else
			view.was.Visible = offer.was ~= nil
		end
	end
	local club = offer.kind == CLUB_KIND
	if view.priceIcon then
		view.priceIcon.Image = attribute(if offer.robux then "RobuxIcon" else "MedalIcon")
		view.priceIcon.Visible = not club
	end
	-- The price sits right of its icon; with no icon (JOIN) it centres in the button.
	local home = view.priceHome
	if view.price and home then
		view.price.Position = if club then UDim2.fromScale(0.5, home.Position.Y.Scale) else home.Position
		view.price.Size = if club then UDim2.fromScale(CENTRED_PRICE_WIDTH, home.Size.Y.Scale) else home.Size
	end
	if view.button then
		view.button.ImageColor3 = colorAttribute(
			if club then "ClubColor" elseif offer.robux then "RobuxColor" else "MedalColor",
			view.button.ImageColor3
		)
	end
end

local function sweep()
	local gradient = ui and ui.shine
	if gradient then
		gradient.Offset = Vector2.new(-1, 0)
		TweenService:Create(gradient, TweenInfo.new(SHINE_SWEEP_SECONDS, Enum.EasingStyle.Quad), { Offset = Vector2.new(1, 0) }):Play()
	end
end

-- The card tips away and shrinks, takes the next offer unseen, then springs back.
local function swap(offer: Offer)
	local view = ui :: Ui
	local pop = view.pop
	if not pop or not shown then
		paint(offer)
		return
	end
	local out = TweenInfo.new(SWAP_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	TweenService:Create(pop, out, { Scale = 0 }):Play()
	TweenService:Create(view.card, out, { Rotation = SWAP_TILT }):Play()
	task.delay(SWAP_SECONDS, function()
		paint(offer)
		view.card.Rotation = -SWAP_TILT
		local back = TweenInfo.new(SWAP_SECONDS * 1.6, Enum.EasingStyle.Back)
		TweenService:Create(pop, back, { Scale = 1 }):Play()
		TweenService:Create(view.card, back, { Rotation = 0 }):Play()
		Sfx.Play("UI_Pop", 0.4)
		sweep()
	end)
end

local function hidden(): boolean
	return ServerRole.IsMatchServer()
		or Players.LocalPlayer:GetAttribute(GUIDE_ATTRIBUTE) ~= nil
		or not LobbyPace.IsUnlocked("Offers")
end

local function step()
	local view = ui
	if not view then
		return
	end
	local slot = view.card.Parent :: GuiObject
	local now = os.clock()
	local endsAt = starterEndsAt()
	local offer: Offer? = nil
	if hidden() then
		slot.Visible = false
		return
	elseif endsAt > 0 then
		offer = starterOffer(endsAt)
	elseif shown and shown.kind and now < nextRotate then
		offer = shown
	else
		offer = featured()
		nextRotate = now + HudOfferConfig.RotateSeconds
	end
	slot.Visible = offer ~= nil
	if not offer then
		shown = nil
		return
	end
	if not shown or shown.title ~= offer.title then
		swap(offer)
	elseif endsAt > 0 then
		setText(view.info, offer.info)
	end
	local left = endsAt - os.time()
	local hurry = endsAt > 0 and left <= HudOfferConfig.HurrySeconds
	if view.info then
		view.info.TextColor3 = if hurry and math.sin(now * 8) > 0 then HURRY_COLOR else view.infoColor
	end
	if view.pop and view.pop.Scale > 0.98 then
		view.pop.Scale = 1 + math.sin(now * BREATHE_SPEED) * BREATHE
	end
	if hurry then
		view.card.Rotation = math.sin(now * 14) * HURRY_TILT
	end
	if view.bob then
		view.bob.Scale = 1 + math.sin(now * 3) * BOB
	end
	if now >= nextShine then
		nextShine = now + HudOfferConfig.ShineSeconds
		sweep()
	end
end

local function onTap()
	local offer = shown
	if not offer then
		return
	end
	Sfx.Play("UI_Pop")
	if not offer.kind then
		local panel = Loader.StarterPackPanelController
		if not panel or not panel:Show() then
			PromptProduct:Fire({ key = STARTER_KEY })
		end
		return
	end
	if offer.kind == CLUB_KIND then
		local vip = Loader.VipPanelController
		if vip then
			vip:Show()
		end
		return
	end
	local shop = Loader.LobbyShopController
	if shop and shop.ShowItem then
		shop:ShowItem(offer.kind, offer.id :: string)
	end
end

local function onCosmetics(data: any)
	if type(data) ~= "table" then
		return
	end
	for kind, key in { Skin = "skins", Explosion = "explosions" } do
		local rows = data[key]
		for _, row in if type(rows) == "table" then rows else {} do
			if type(row) == "table" and type(row.id) == "string" then
				ownedCosmetics[`{kind}:{row.id}`] = row.owned == true
			end
		end
	end
end

local function tileText(tile: Instance?, value: string)
	local amount = tile and tile:FindFirstChild("amount")
	if amount and amount:IsA("TextLabel") then
		amount.Text = value
	end
end

-- The authored `medals`, `ticket` and `weapon` tiles, labelled from what the Starter Pack actually grants.
local function fillContents(contents: Instance)
	local starter = PremiumShopConfig.Products.StarterPack
	local grant = starter and starter.Grant
	if not grant then
		return
	end
	tileText(contents:FindFirstChild("medals"), Format.Comma(grant.Medals or 0))
	local tickets = grant.Items and grant.Items.SkinTicket or 0
	local ticket = contents:FindFirstChild("ticket")
	-- Where paid random items are restricted the ticket is paid as one named skin, shown before the buy.
	local fixed = FixedPrize.Read(Players.LocalPlayer, "SkinTicket")
	tileText(ticket, if fixed then fixed.label elseif tickets > 1 then `{tickets} SKIN TICKETS` else "SKIN TICKET")
	local ticketIcon = ticket and ticket:FindFirstChild("icon")
	if fixed and ticketIcon and ticketIcon:IsA("ImageLabel") then
		IconArt.Apply(ticketIcon, fixed.image)
	end
	local weaponId = grant.Weapon
	local tile = contents:FindFirstChild("weapon")
	if weaponId and tile then
		local weapon = WeaponConfig.Weapons[weaponId]
		tileText(tile, string.upper(if weapon then weapon.name else weaponId))
		local icon = tile:FindFirstChild("icon")
		if icon and icon:IsA("ImageLabel") then
			IconArt.Apply(icon, ImagesConfig.Weapon(weaponId))
		end
	end
end

local function readLayouts(card: GuiObject): { Layout }
	local layouts = {}
	local objects: { Instance } = card:GetDescendants()
	table.insert(objects, card)
	for _, object in objects do
		if not object:IsA("GuiObject") then
			continue
		end
		local position, size = object:GetAttribute(COMPACT_POSITION), object:GetAttribute(COMPACT_SIZE)
		if typeof(position) ~= "UDim2" and typeof(size) ~= "UDim2" then
			continue
		end
		table.insert(layouts, {
			object = object,
			wide = { object.Position, object.Size },
			compact = {
				if typeof(position) == "UDim2" then position else object.Position,
				if typeof(size) == "UDim2" then size else object.Size,
			},
		})
	end
	return layouts
end

local function bind(gui: Instance): boolean
	local node: Instance? = gui
	for _, name in CARD_PATH do
		node = node and node:FindFirstChild(name)
	end
	if not node or not node:IsA("ImageLabel") then
		log:WarnOnce(
			"offer_card",
			"%s/%s ImageLabel is missing; the HUD offer card never shows",
			GUI_NAME,
			table.concat(CARD_PATH, "/")
		)
		return false
	end
	local card = node
	local info = textOf(card, "info_text")
	local icon = child(card, "item_icon")
	local button = child(card, "buy_button")
	local priceIcon = child(button, "price_icon")
	local shine = child(card, "shine")
	local gradient = shine and shine:FindFirstChildOfClass("UIGradient")
	local contents = card:FindFirstChild("contents")
	local was = child(card, "old_price")
	local price = if button then textOf(button, "price_text") else nil
	ui = {
		card = card,
		layouts = readLayouts(card),
		pop = card:FindFirstChildOfClass("UIScale"),
		icon = if icon and icon:IsA("ImageLabel") then icon else nil,
		bob = icon and icon:FindFirstChildOfClass("UIScale"),
		title = textOf(card, "title_text"),
		titleShadow = textOf(card, "title_text_shadow"),
		info = info,
		tag = textOf(card, "tag_text"),
		button = if button and button:IsA("ImageButton") then button else nil,
		priceIcon = if priceIcon and priceIcon:IsA("ImageLabel") then priceIcon else nil,
		price = price,
		priceHome = if price then { Position = price.Position, Size = price.Size } else nil,
		shine = gradient,
		contents = if contents and contents:IsA("GuiObject") then contents else nil,
		was = if was and was:IsA("TextLabel") then was else nil,
		infoColor = if info then info.TextColor3 else Color3.new(1, 1, 1),
	}
	if contents then
		fillContents(contents)
		janitor:Add(FixedPrize.Changed(Players.LocalPlayer, "SkinTicket"):Connect(function()
			fillContents(contents)
		end), "Disconnect")
	end
	for _, name in { "hit_button", "buy_button" } do
		local target = child(card, name)
		if target and target:IsA("GuiButton") then
			janitor:Add(target.Activated:Connect(onTap), "Disconnect")
		end
	end
	return true
end

function HudOfferController:Init() end

function HudOfferController:Start()
	if not bind(ClientReady.WaitForGui(GUI_NAME)) then
		return
	end
	janitor:Add(CosmeticsSnapshot.OnClientEvent:Connect(onCosmetics), "Disconnect")
	RequestCosmetics:Fire({})
	RequestArsenal:Fire({})
	janitor:Add(RunService.Heartbeat:Connect(step), "Disconnect")
end

return HudOfferController
