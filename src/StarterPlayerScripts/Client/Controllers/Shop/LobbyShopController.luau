--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local CrateConfig = require(ReplicatedStorage.Shared.Config.CrateConfig)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local PremiumShopConfig = require(ReplicatedStorage.Shared.Config.PremiumShopConfig)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local CardKit = require(script.Parent.Parent:WaitForChild("Lobby"):WaitForChild("CardKit"))
local LobbyPanels = require(script.Parent.Parent:WaitForChild("Lobby"):WaitForChild("LobbyPanels"))
local ArenaArsenal = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("ArenaArsenal"))
local ShopMotion = require(script.Parent:WaitForChild("ShopMotion"))
local ShopText = require(script.Parent:WaitForChild("ShopText"))
local WeaponView = require(script.Parent:WaitForChild("WeaponView"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local ShopSnapshot = Packet("ShopSnapshot")
local RequestShop = Packet("RequestShop")
local FunnelStep = Packet("FunnelStep")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local ArsenalSnapshot = Packet("ArsenalSnapshot")
local RequestArsenal = Packet("RequestArsenal")
local DailyRewardUpdate = Packet("DailyRewardUpdate")
local ClaimDailyReward = Packet("ClaimDailyReward")
local RequestDailyRewardData = Packet("RequestDailyRewardData")
local PromptProduct = Packet("PromptProduct")
local PromptGamepass = Packet("PromptGamepass")
local OpenCrate = Packet("OpenCrate")

local PANEL_NAME = "Shop"
local GUI_NAME = "LobbyShop"
local ROOT_NAME = "Shop"
local DIM = 0.45
local CLAIM_POP = 1.25
local TANK_DISTANCE = 1.55
local WEAPON_DISTANCE = 1.4
local WEAPON_YAW = math.rad(-30)
local CRATES_TAB = "tab_crates"
local DAILY_TAB = "tab_daily"
local TAB_DIM = 0.35
local SCROLL_SECONDS = 0.35
-- A section counts as the one being read once its header is this far up the visible list.
local READING_LINE = 0.3
local CRATE_ROW = "crate_row"
local OWNED_CARD_COLOR = Color3.fromRGB(150, 150, 160)
local FREE_TAG_COLOR = Color3.fromRGB(86, 196, 92)
local PREMIUM_TAG_COLOR = Color3.fromRGB(240, 176, 40)
-- A bulk pack shows its saving only from this many percent up.
local MIN_SAVING = 5
local SAVING_COLOR = "#FFE246"
local OWNED_VIEW_COLOR = Color3.fromRGB(120, 120, 130)
-- The shop is one list; each tab scrolls to its section's header.
local TAB_HEADERS: { [string]: string } = {
	tab_crates = "header_crates",
	tab_weapons = "header_weapons",
	tab_explosions = "header_explosions",
	tab_skins = "header_skins",
	tab_daily = "header_daily",
	tab_medals = "header_medals",
}

type Daily = { day: number, claimed: number, canClaim: boolean, secondsLeft: number }

-- A drop takes the weapon rarity with the same chance per roll (Common 15% ... Mythic 0.1%) for its colour and card.
local RARITY_FLOORS = { 10, 5, 2, 0.5, 0.2, 0 }
local CARD_TINT = { "TintBlue", "TintBlue", "TintBlue", "TintPurple", "TintYellow", "TintYellow" }

local LobbyShopController = {}

local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local root: GuiObject? = nil
local scroll: ScrollingFrame? = nil
local tabButtons: { [string]: GuiObject } = {}
local tabColors: { [string]: Color3 } = {}
local litTab = ""
local premium: { [string]: any } = {}
local ownedExplosions: { [string]: boolean } = {}
local daily: Daily? = nil
local stopIdle: (() -> ())? = nil
local dailyAt = os.clock()

local function child(parent: Instance?, name: string): any
	return parent and parent:FindFirstChild(name)
end

local function setText(label: Instance?, text: string)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

local function dim(target: Instance?, dimmed: boolean)
	if target and target:IsA("GuiButton") then
		target.AutoButtonColor = not dimmed
		if target:IsA("ImageButton") then
			target.ImageTransparency = if dimmed then DIM else 0
		end
	end
end

local function connect(button: Instance?, onClick: () -> ())
	if button and button:IsA("GuiButton") then
		cardJanitor:Add(button.Activated:Connect(onClick), "Disconnect")
	end
end

-- Same-named siblings in their on-screen order: LayoutOrder first, then the order they were authored in.
local function named(parent: Instance?, name: string): { GuiObject }
	local list = {}
	if not parent then
		return list
	end
	local authored: { [GuiObject]: number } = {}
	for index, item in parent:GetChildren() do
		if item.Name == name and item:IsA("GuiObject") then
			table.insert(list, item)
			authored[item] = index
		end
	end
	table.sort(list, function(a, b)
		if a.LayoutOrder ~= b.LayoutOrder then
			return a.LayoutOrder < b.LayoutOrder
		end
		return authored[a] < authored[b]
	end)
	return list
end

local function lightTab(tab: string)
	if litTab == tab then
		return
	end
	litTab = tab
	for name, button in tabButtons do
		local color = tabColors[name]
		if color and button:IsA("ImageButton") then
			button.ImageColor3 = if name == tab then color else color:Lerp(Color3.new(0, 0, 0), TAB_DIM)
		end
	end
end

-- Where a section's header sits in the list's canvas.
local function headerTop(list: ScrollingFrame, tab: string): number?
	local header = child(list, TAB_HEADERS[tab])
	if not header or not header:IsA("GuiObject") or not header.Visible then
		return nil
	end
	return header.AbsolutePosition.Y - list.AbsolutePosition.Y + list.CanvasPosition.Y
end

-- Lights the tab of the section being read: the last header above the reading line.
local function followScroll()
	local list = scroll
	if not list then
		return
	end
	local line = list.CanvasPosition.Y + list.AbsoluteSize.Y * READING_LINE
	local best, bestTop = CRATES_TAB, -math.huge
	for tab in TAB_HEADERS do
		local top = headerTop(list, tab)
		if top and top <= line and top > bestTop then
			best, bestTop = tab, top
		end
	end
	lightTab(best)
end

local function scrollTo(tab: string, instant: boolean?)
	local list = scroll
	local top = list and headerTop(list, tab)
	if not list or not top then
		return
	end
	local limit = math.max(0, list.AbsoluteCanvasSize.Y - list.AbsoluteSize.Y)
	local goal = Vector2.new(0, math.clamp(top, 0, limit))
	lightTab(tab)
	if instant then
		list.CanvasPosition = goal
		return
	end
	local header = child(list, TAB_HEADERS[tab])
	if header then
		ShopMotion.Section(list, header)
	end
	TweenService:Create(
		list,
		TweenInfo.new(SCROLL_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ CanvasPosition = goal }
	):Play()
end

local function tintGlow(card: Instance, color: Color3?)
	local glow = child(card, "card_glow")
	if glow and glow:IsA("ImageLabel") and color then
		glow.ImageColor3 = color
	end
end

local function paintWarWeapons()
	local cards = named(child(scroll, "weapons_container"), "Weapon_image")
	local index = 0
	for _, id in WeaponConfig.Order do
		local weapon = WeaponConfig.Weapons[id]
		if not weapon or not weapon.paid then
			continue
		end
		index += 1
		local card = cards[index]
		if not card then
			break
		end
		local owned = ArenaArsenal.unlocked[id] == true
		setText(child(child(card, "name_label"), "name_text"), string.upper(weapon.name))
		tintGlow(card, ArenaArsenal.RarityColor(id))
		setText(child(card, "stat_text"), `{weapon.damage}-{weapon.maxDamage} DMG`)
		local button = child(card, "but_button")
		setText(child(button, "coin_text"), if owned then "OWNED" else "WAR CRATE")
		local coin = child(button, "coin_icon")
		if coin and coin:IsA("GuiObject") then
			coin.Visible = false
		end
		dim(button, owned)
		connect(button, function()
			if not owned then
				scrollTo(CRATES_TAB)
			end
		end)
	end
	for extra = index + 1, #cards do
		cards[extra].Visible = false
	end
end

local function priceIcon(button: Instance): ImageLabel?
	local icon = child(button, "coin_icon") or button:FindFirstChildWhichIsA("ImageLabel")
	return if icon and icon:IsA("ImageLabel") then icon else nil
end

local function attribute(target: Instance?, name: string): string?
	local value = target and target:GetAttribute(name)
	return if type(value) == "string" and value ~= "" then value else nil
end

local function colorAttribute(target: Instance?, name: string): Color3?
	local value = target and target:GetAttribute(name)
	return if typeof(value) == "Color3" then value else nil
end

local function oddsText(percent: number): string
	local text = string.format("%.1f", percent)
	return (if string.sub(text, -2) == ".0" then string.sub(text, 1, -3) else text) .. "%"
end

local function dropTitle(drop: CrateConfig.Drop): string
	if drop.kind == "WeaponXp" and drop.amount then
		return `{Format.Comma(drop.amount)} XP`
	elseif drop.kind == "Medals" and drop.amount then
		return `{Format.Comma(drop.amount)} MEDALS`
	end
	return string.upper(drop.name)
end

local function ownsDrop(drop: CrateConfig.Drop): boolean
	if drop.kind == "Skin" then
		local skins = premium.ownedSkins
		return type(skins) == "table" and skins[drop.id] == true
	elseif drop.kind == "Weapon" then
		return ArenaArsenal.unlocked[drop.id] == true
	elseif drop.kind == "Explosion" then
		return ownedExplosions[drop.id] == true
	end
	return false
end

local function packPrice(pack: CrateConfig.Pack): number
	return pack.medals or pack.robux or 0
end

-- Percent saved per crate against the single crate bought with the same currency.
local function savingOf(crate: CrateConfig.Crate, pack: CrateConfig.Pack): number
	if pack.count <= 1 then
		return 0
	end
	for _, single in crate.packs do
		if single.count == 1 and (single.medals ~= nil) == (pack.medals ~= nil) and packPrice(single) > 0 then
			return math.floor((1 - packPrice(pack) / (packPrice(single) * pack.count)) * 100 + 0.5)
		end
	end
	return 0
end

local function rarityRank(percent: number): number
	for index, floor in RARITY_FLOORS do
		if percent >= floor then
			return index
		end
	end
	return #RARITY_FLOORS
end

-- The authored items, plus copies of the first when there are more to show (their list scrolls).
local function enough(parent: Instance?, name: string, count: number): { GuiObject }
	local items = named(parent, name)
	local template = items[1]
	while parent and template and #items < count do
		local item = template:Clone()
		item.Parent = parent
		janitor:Add(item, "Destroy")
		table.insert(items, item)
	end
	return items
end

-- A weapon with no render shows its model; a card already showing it is left alone.
local function showWeapon(view: ViewportFrame, drop: CrateConfig.Drop): boolean
	if drop.kind ~= "Weapon" then
		return false
	end
	if view:GetAttribute("ShownWeapon") == drop.id then
		return true
	end
	local shown = WeaponView.Fill(view, drop.id, WEAPON_DISTANCE, WEAPON_YAW) ~= nil
	view:SetAttribute("ShownWeapon", if shown then drop.id else nil)
	return shown
end

-- Each crate lists what it can drop, most common first, with the odds the server rolls; a skin shows its tank.
local function paintDrops(row: Instance, crate: CrateConfig.Crate)
	local cards = enough(child(row, "drops"), "drop_card", #crate.drops)
	local odds = CrateConfig.Odds(crate.drops)
	for index, card in cards do
		local drop = crate.drops[index]
		card.LayoutOrder = index
		card.Visible = drop ~= nil
		if not drop then
			continue
		end
		local rank = rarityRank(odds[index])
		local owned = ownsDrop(drop)
		if card:IsA("ImageLabel") then
			card.ImageColor3 = if owned then OWNED_CARD_COLOR else colorAttribute(card, CARD_TINT[rank]) or card.ImageColor3
		end
		local icon = child(card, "drop_icon")
		local render = if drop.kind == "Skin"
			then ImagesConfig.Skin(drop.id)
			elseif drop.kind == "Weapon" then ImagesConfig.Weapon(drop.id)
			elseif drop.kind == "Explosion" then ImagesConfig.Explosion(drop.id)
			else ""
		local pictured = CardKit.Picture(icon, render)
		if icon and icon:IsA("ImageLabel") then
			icon.ImageColor3 = if owned then OWNED_VIEW_COLOR else Color3.new(1, 1, 1)
		end
		local view = child(card, "drop_view")
		local shown = false
		if view and view:IsA("ViewportFrame") and not pictured then
			shown = if drop.kind == "Skin" then CardKit.ShowTank(view, drop.id, TANK_DISTANCE) else showWeapon(view, drop)
		end
		if view and view:IsA("ViewportFrame") then
			view.Visible = shown
			view.ImageColor3 = if owned then OWNED_VIEW_COLOR else Color3.new(1, 1, 1)
		end
		local glyph = child(card, "drop_glyph")
		if glyph and glyph:IsA("TextLabel") then
			local symbols, color = CardKit.BlastGlyphs(drop.id)
			glyph.Visible = drop.kind == "Explosion" and not pictured
			glyph.Text = symbols
			glyph.TextColor3 = color or Color3.new(1, 1, 1)
		end
		setText(child(card, "drop_name"), dropTitle(drop))
		local chance = child(card, "drop_odds")
		setText(chance, oddsText(odds[index]))
		if chance and chance:IsA("TextLabel") then
			chance.Visible = not owned
			chance.TextColor3 = WeaponConfig.Rarities[rank].color
		end
		local stamp = child(card, "owned_text")
		if stamp and stamp:IsA("GuiObject") then
			stamp.Visible = owned
		end
	end
end

-- Free crates sell for Medals (green buttons), premium ones for Robux (red buttons).
local function paintCrate(row: GuiObject)
	local crate = CrateConfig.Crates[row:GetAttribute("CrateId") :: any]
	if not crate then
		row.Visible = false
		return
	end
	row.Visible = crate.enabled and premium.paidRandomAllowed == true
	setText(child(row, "title_text"), string.upper(crate.name))
	local free = crate.packs[1] ~= nil and crate.packs[1].medals ~= nil
	local tag = child(row, "tier_tag")
	if tag and tag:IsA("GuiObject") then
		tag.BackgroundColor3 = if free then FREE_TAG_COLOR else PREMIUM_TAG_COLOR
		setText(child(tag, "tag_text"), if free then "FREE" else "PREMIUM")
	end
	paintDrops(row, crate)
	local packs = crate.packs
	local frame = child(row, "Button_frame")
	local buttons = enough(frame, "pack_button", #packs)
	for index, button in buttons do
		local pack = packs[index]
		button.Visible = pack ~= nil
		if not pack then
			continue
		end
		local saving = savingOf(crate, pack)
		local countLabel = child(button, "count_text")
		if countLabel and countLabel:IsA("TextLabel") then
			local count = if pack.count == 1 then "1 Crate" else `{pack.count} Crates`
			countLabel.RichText = true
			countLabel.Text = if saving >= MIN_SAVING then `{count} <font color="{SAVING_COLOR}">-{saving}%</font>` else count
		end
		local medals = pack.medals
		setText(
			child(button, "price_text"),
			if medals then Format.Comma(medals) else ShopText.Robux(pack.product :: string, pack.robux or 0)
		)
		local icon = priceIcon(button)
		local image = attribute(frame, if medals then "MedalIcon" else "RobuxIcon")
		if icon and image then
			icon.Image = image
		end
		if button:IsA("ImageButton") then
			button.ImageColor3 = colorAttribute(button, if medals then "MedalColor" else "RobuxColor") or button.ImageColor3
		end
		connect(button, function()
			if medals then
				OpenCrate:Fire({ crateId = crate.id, count = pack.count, medals = true })
			else
				PromptProduct:Fire({ kind = "crate", crateId = crate.id, count = pack.count })
			end
		end)
	end
end

local function bundleOrder(a: string, b: string): boolean
	return PremiumShopConfig.MedalBundles[a].Order < PremiumShopConfig.MedalBundles[b].Order
end

local function paintBundles()
	local ids = {}
	for id in PremiumShopConfig.MedalBundles do
		table.insert(ids, id)
	end
	table.sort(ids, bundleOrder)
	for index = 1, 6 do
		local card = scroll and scroll:FindFirstChild(`bundle_{index}`, true)
		if not card or not card:IsA("GuiObject") then
			continue
		end
		local id = ids[index]
		card.Visible = id ~= nil
		if not id then
			continue
		end
		local bundle = PremiumShopConfig.MedalBundles[id]
		setText(child(card, "name_text"), string.upper(bundle.Name))
		setText(child(card, "amount_text"), Format.Comma(bundle.Medals))
		local button = child(card, "buy_button")
		setText(child(button, "price_text"), ShopText.Robux(bundle.Product, bundle.Robux))
		connect(button, function()
			PromptProduct:Fire({ kind = "medals", id = id })
		end)
	end
end

-- Colours are attributes (on the card, else on `days`) so they can be retuned in Studio.
local function tint(target: Instance?, days: Instance?, key: string)
	if not target or not target:IsA("GuiObject") then
		return
	end
	local color = target:GetAttribute(key)
	if typeof(color) ~= "Color3" and days then
		color = days:GetAttribute(key)
	end
	if typeof(color) == "Color3" then
		target.BackgroundColor3 = color
	end
end

local function paintDays()
	local status = daily
	local days = child(scroll, "days")
	for index, day in RewardsConfig.Daily.Days do
		local card = scroll and scroll:FindFirstChild(`day_{index}`, true)
		if not card then
			continue
		end
		setText(child(card, "day_text"), `DAY {index}`)
		local button = child(card, "claim_button")
		local label = button and button:FindFirstChildOfClass("TextLabel")
		local isToday = status ~= nil and status.day == index
		local done = status ~= nil and index <= status.claimed
		local ready = isToday and status ~= nil and status.canClaim
		local text = day.text
		if ready then
			text = "CLAIM"
		elseif isToday and status then
			text = Format.Clock(math.max(0, status.secondsLeft - (os.clock() - dailyAt)))
		elseif done then
			text = "CLAIMED"
		end
		setText(label, string.upper(text))
		tint(card, days, if done then "ClaimedColor" elseif isToday then "TodayColor" else "LockedColor")
		tint(button, days, if ready then "ReadyButtonColor" else "WaitButtonColor")
		dim(button, not ready)
	end
end

local function bindDays()
	for index in RewardsConfig.Daily.Days do
		local card = scroll and scroll:FindFirstChild(`day_{index}`, true)
		connect(child(card, "claim_button"), function()
			local status = daily
			if status and status.canClaim and status.day == index then
				ClaimDailyReward:Fire({})
			end
		end)
	end
end

local function paintExplosions()
	local cards = named(child(scroll, "names"), "explosion_card")
	local index = 0
	for _, explosion in ExplosionConfig.Explosions do
		if explosion.free then
			continue
		end
		index += 1
		local card = cards[index]
		if not card then
			break
		end
		local owned = ownedExplosions[explosion.id] == true
		setText(child(child(card, "name_label"), "name_text"), string.upper(explosion.name))
		tintGlow(card, if explosion.palette then explosion.palette.fireball else nil)
		local pictured = CardKit.Picture(child(card, "explosion_icon"), ImagesConfig.Explosion(explosion.id))
		local glyph = child(card, "glyph_text")
		if glyph and glyph:IsA("TextLabel") then
			glyph.Visible = not pictured
			local text, color = CardKit.BlastGlyphs(explosion.id)
			glyph.Text = text
			glyph.TextColor3 = color or glyph.TextColor3
		end
		local button = child(card, "claim_button")
		local label = button and button:FindFirstChildOfClass("TextLabel")
		setText(label, if owned then "OWNED" else "BLAST CRATE")
		dim(button, owned)
		connect(button, function()
			if not owned then
				scrollTo(CRATES_TAB)
			end
		end)
	end
	for extra = index + 1, #cards do
		cards[extra].Visible = false
	end
end

local function fillOffer(card: Instance, name: string, details: { string }, price: string, onBuy: (() -> ())?)
	setText(child(child(card, "name_label"), "name_text"), string.upper(name))
	for index = 1, 2 do
		setText(child(child(card, `detail_label_{index}`), "detail_text"), details[index] or "")
	end
	local button = child(card, "buy_button")
	setText(child(button, "price_text"), price)
	dim(button, onBuy == nil)
	if onBuy then
		connect(button, onBuy)
	end
end

local function ownsPass(key: string): boolean
	local data = Players.LocalPlayer:FindFirstChild("PlayerData")
	local passes = data and data:FindFirstChild("GamePasses")
	local value = passes and passes:FindFirstChild(key)
	return value ~= nil and value:IsA("BoolValue") and value.Value
end

local function paintGamepasses()
	local cards = named(child(scroll, "gamepasses"), "offer_card")
	local vip = PremiumShopConfig.GamePasses.VIP
	if cards[1] then
		local owned = ownsPass(vip.DataKey)
		local buy = function()
			PromptGamepass:Fire({ key = "VIP" })
		end
		local price = if owned then "OWNED" else "BUY"
		fillOffer(cards[1], vip.Display.Name, { vip.Display.Blurb }, price, if owned then nil else buy)
	end
	local starter = PremiumShopConfig.Products.StarterPack
	if cards[2] and starter then
		local medals = starter.Grant and starter.Grant.Medals or 0
		local price = ShopText.Robux("StarterPack", starter.Robux or 0)
		fillOffer(cards[2], "Starter Pack", { `{Format.Comma(medals)} Medals`, "One time only" }, price, function()
			PromptProduct:Fire({ key = "StarterPack" })
		end)
	end
end

local function paintSkins()
	local section = child(scroll, "skins")
	local cards = named(section, "offer_card")
	local template = cards[1]
	if not template then
		return
	end
	local ids = {}
	for id in PremiumShopConfig.SkinProducts do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return PremiumShopConfig.SkinProducts[a].Order < PremiumShopConfig.SkinProducts[b].Order
	end)
	-- The authored section holds sample cards; one card per paid skin is cloned from the first.
	for index = #cards + 1, #ids do
		local copy = template:Clone()
		copy.LayoutOrder = template.LayoutOrder + index
		copy.Parent = section
		table.insert(cards, copy)
	end
	local ownedSkins = if type(premium.ownedSkins) == "table" then premium.ownedSkins else {}
	for index, card in cards do
		local id = ids[index]
		card.Visible = id ~= nil
		if not id then
			continue
		end
		local skin = PremiumShopConfig.SkinProducts[id]
		local tier = PremiumShopConfig.SkinTiers[skin.Tier]
		local owned = ownedSkins[id] == true
		fillOffer(card, skin.Name, { if tier then `{tier.Name} skin` else "Skin", "Tank skin" }, if owned
			then "OWNED"
			else ShopText.Robux(skin.Product, if tier then tier.Robux else 0), if owned
			then nil
			else function()
				PromptProduct:Fire({ kind = "skin", id = id })
			end)
		local icon = child(card, "skin_icon")
		local pictured = CardKit.SkinIcon(icon, id)
		if icon and icon:IsA("ImageLabel") then
			icon.ImageColor3 = if owned then OWNED_VIEW_COLOR else Color3.new(1, 1, 1)
		end
		local view = child(card, "skin_view")
		local modelled = not pictured
			and view ~= nil
			and view:IsA("ViewportFrame")
			and CardKit.ShowTank(view, id, TANK_DISTANCE)
		if view and view:IsA("ViewportFrame") then
			view.Visible = modelled
			view.ImageColor3 = if owned then OWNED_VIEW_COLOR else Color3.new(1, 1, 1)
		end
		local art = child(card, "ImageLabel")
		if art and art:IsA("GuiObject") then
			art.Visible = not pictured and not modelled
		end
	end
end

local function render()
	if not root or not root.Visible then
		return
	end
	cardJanitor:Cleanup()
	paintWarWeapons()
	for _, row in named(scroll, CRATE_ROW) do
		paintCrate(row)
	end
	paintBundles()
	bindDays()
	paintDays()
	paintExplosions()
	paintGamepasses()
	paintSkins()
end

-- Today's daily reward is ready (the lobby HUD shows a dot on SHOP).
function LobbyShopController:DailyReady(): boolean
	local status = daily
	return status ~= nil and (status.canClaim or status.secondsLeft - (os.clock() - dailyAt) <= 0)
end

local function open()
	if not root then
		return
	end
	root.Visible = true
	RequestShop:Fire({})
	RequestCosmetics:Fire({})
	RequestArsenal:Fire({})
	RequestDailyRewardData:Fire({})
	render()
	if LobbyShopController:DailyReady() then
		scrollTo(DAILY_TAB, true)
	else
		followScroll()
	end
	UiMotion.StaggerChildren(scroll)
	local tabs = {}
	for _, tab in tabButtons do
		table.insert(tabs, tab)
	end
	ShopMotion.Tabs(tabs)
	if stopIdle then
		stopIdle()
	end
	stopIdle = if scroll then ShopMotion.Idle(scroll) else nil
end

local function close()
	if stopIdle then
		stopIdle()
		stopIdle = nil
	end
	if root then
		root.Visible = false
	end
end

-- Opens the shop at its crates (the lobby CRATES button).
function LobbyShopController:ShowCrates()
	LobbyPanels.Open(PANEL_NAME)
	scrollTo(CRATES_TAB, true)
	FunnelStep:Fire({ funnel = "Crate", step = "CratesShown" })
end

-- Opens the shop at today's daily reward (the top bar's DAILY icon).
function LobbyShopController:ShowDaily()
	LobbyPanels.Open(PANEL_NAME)
	scrollTo(DAILY_TAB, true)
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("Background")
	local list = background and background:FindFirstChild("shop_scrolling")
	if not frame or not frame:IsA("GuiObject") or not list or not list:IsA("ScrollingFrame") then
		warn(`[LobbyShopController] {GUI_NAME}/{ROOT_NAME} is missing a part`)
		return false
	end
	frame.Visible = false
	root = frame
	scroll = list
	-- The canvas follows the list: the sections are sized by width, which automatic canvas sizing ignores.
	local layout = list:FindFirstChildOfClass("UIListLayout")
	if layout then
		local function fit()
			list.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y)
		end
		janitor:Add(layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit), "Disconnect")
		fit()
	end
	janitor:Add(list:GetPropertyChangedSignal("CanvasPosition"):Connect(followScroll), "Disconnect")
	ShopMotion.Cards(list)
	for tabName in TAB_HEADERS do
		local tab = child(child(frame, "Buttons"), tabName)
		if tab and tab:IsA("GuiButton") then
			tabButtons[tabName] = tab
			tabColors[tabName] = if tab:IsA("ImageButton") then tab.ImageColor3 else Color3.new(1, 1, 1)
			janitor:Add(tab.Activated:Connect(function()
				scrollTo(tabName)
			end), "Disconnect")
		end
	end
	local closeButton = child(background, "Close_button")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	return true
end

function LobbyShopController:Init() end

function LobbyShopController:Start()
	if not bind() then
		return
	end
	janitor:Add(cardJanitor, "Destroy")
	janitor:Add(ShopSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and type(data.premium) == "table" then
			premium = data.premium
			render()
		end
	end), "Disconnect")
	janitor:Add(CosmeticsSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.explosions) ~= "table" then
			return
		end
		table.clear(ownedExplosions)
		for _, row in data.explosions do
			if type(row) == "table" and type(row.id) == "string" then
				ownedExplosions[row.id] = row.owned == true
			end
		end
		render()
	end), "Disconnect")
	janitor:Add(ArsenalSnapshot.OnClientEvent:Connect(function(data: any)
		ArenaArsenal.Apply(data)
		render()
	end), "Disconnect")
	janitor:Add(DailyRewardUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.day) ~= "number" then
			return
		end
		local before = if daily then daily.claimed else nil
		daily = {
			day = data.day,
			claimed = tonumber(data.claimed) or 0,
			canClaim = data.canClaim == true,
			secondsLeft = tonumber(data.secondsLeft) or 0,
		}
		dailyAt = os.clock()
		render()
		local now = (daily :: Daily).claimed
		local card = if before and now > before and scroll then scroll:FindFirstChild(`day_{now}`, true) else nil
		if card and card:IsA("GuiObject") and root and root.Visible then
			UiMotion.Pop(card, CLAIM_POP)
			Sfx.Play("UI_Pop")
		end
	end), "Disconnect")
	ShopText.OnPricesChanged(render)

	local running = true
	janitor:Add(function()
		running = false
	end, true)
	task.spawn(function()
		while running do
			task.wait(1)
			if root and root.Visible and daily and not daily.canClaim then
				paintDays()
			end
		end
	end)

	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
	})
end

return LobbyShopController
