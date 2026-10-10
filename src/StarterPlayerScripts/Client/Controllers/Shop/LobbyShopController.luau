--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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
local ShopText = require(script.Parent:WaitForChild("ShopText"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local ShopSnapshot = Packet("ShopSnapshot")
local RequestShop = Packet("RequestShop")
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
local CRATES_PAGE = "crates_page"
local CRATES_TAB = "tab_crates"
local DAILY_TAB = "tab_daily"
local NAME_START = 0.07
local NAME_AFTER_VIEW = 0.29
local TAB_DIM = 0.35
-- A bulk pack shows its saving only from this many percent up.
local MIN_SAVING = 5
local SAVING_COLOR = "#FFE246"
local OWNED_VIEW_COLOR = Color3.fromRGB(120, 120, 130)
-- Each tab is a page: the crates tab shows the crates page, the rest show only their own list sections.
local PAGES: { [string]: { string } } = {
	tab_crates = {},
	tab_weapons = { "header_weapons", "weapons_container" },
	tab_explosions = { "header_explosions", "names" },
	tab_skins = { "header_skins", "skins" },
	tab_daily = { "header_daily", "days" },
	tab_medals = { "header_medals", "pack_1", "pack_2", "header_gamepasses", "gamepasses" },
}

type Daily = { day: number, claimed: number, canClaim: boolean, secondsLeft: number }

-- Shop section -> its crates: the free (Medal) one first, then the paid (Robux) one, picked with the section's tabs.
local CRATE_SECTIONS: { { section: string, crates: { string } } } = {
	{ section = "medal_crate", crates = { "Weapon" } },
	{ section = "war_crate", crates = { "War" } },
	{ section = "blast_crate", crates = { "FreeExplosion", "Explosion" } },
	{ section = "skin_crate", crates = { "FreeSkin", "Skin" } },
}
local VARIANT_TABS = { "free_tab", "paid_tab" }
local VARIANT_OFF_BACKGROUND = 0.65
local VARIANT_OFF_TEXT = 0.4
-- A drop's bar takes the colour of the weapon rarity with the same chance per roll (Common 15% ... Mythic 0.1%).
local RARITY_FLOORS = { 10, 5, 2, 0.5, 0.2, 0 }

local LobbyShopController = {}

local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local root: GuiObject? = nil
local scroll: ScrollingFrame? = nil
local cratesPage: GuiObject? = nil
local tabButtons: { [string]: GuiObject } = {}
local tabColors: { [string]: Color3 } = {}
local currentPage = CRATES_TAB
local variantOf: { [string]: number } = {}
local premium: { [string]: any } = {}
local ownedExplosions: { [string]: boolean } = {}
local daily: Daily? = nil
-- Price icons are read from the authored crate buttons so a mixed crate shows the right one per pack.
local medalIcon: string? = nil
local robuxIcon: string? = nil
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

local function selectPage(tab: string)
	if not PAGES[tab] then
		return
	end
	currentPage = tab
	local list, crates = scroll, cratesPage
	local onCrates = tab == CRATES_TAB
	if crates then
		crates.Visible = onCrates
	end
	if list then
		list.Visible = not onCrates
		local shown: { [string]: boolean } = {}
		for _, name in PAGES[tab] do
			shown[name] = true
		end
		for _, item in list:GetChildren() do
			if item:IsA("GuiObject") then
				item.Visible = shown[item.Name] == true
			end
		end
		list.CanvasPosition = Vector2.zero
	end
	for name, button in tabButtons do
		local color = tabColors[name]
		if color and button:IsA("ImageButton") then
			button.ImageColor3 = if name == tab then color else color:Lerp(Color3.new(0, 0, 0), TAB_DIM)
		end
	end
	UiMotion.StaggerChildren(if onCrates then crates else list)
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
				selectPage(CRATES_TAB)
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

local function rarityColor(percent: number): Color3
	for index, floor in RARITY_FLOORS do
		if percent >= floor then
			return WeaponConfig.Rarities[index].color
		end
	end
	return WeaponConfig.Rarities[#WeaponConfig.Rarities].color
end

-- The authored rows, plus copies of the first one when a crate has more drops (the list scrolls).
local function dropRows(list: Instance?, count: number): { GuiObject }
	local rows = named(list, "drop_row")
	local template = rows[1]
	while list and template and #rows < count do
		local row = template:Clone()
		row.Parent = list
		janitor:Add(row, "Destroy")
		table.insert(rows, row)
	end
	return rows
end

-- Each crate lists what it can drop, most common first, with the odds the server rolls; a skin shows its tank.
local function paintDrops(section: Instance, crate: CrateConfig.Crate)
	local list = child(section, "drops")
	local rows = dropRows(list, #crate.drops)
	local odds = CrateConfig.Odds(crate.drops)
	for index, row in rows do
		local drop = crate.drops[index]
		row.LayoutOrder = index
		row.Visible = drop ~= nil
		if not drop then
			continue
		end
		local bar = child(row, "rarity_bar")
		if bar and bar:IsA("GuiObject") then
			bar.BackgroundColor3 = rarityColor(odds[index])
		end
		local owned = ownsDrop(drop)
		local icon = child(row, "drop_icon")
		local render = if drop.kind == "Skin"
			then ImagesConfig.Skin(drop.id)
			elseif drop.kind == "Weapon" then ImagesConfig.Weapon(drop.id)
			else ""
		local pictured = CardKit.Picture(icon, render)
		if icon and icon:IsA("ImageLabel") then
			icon.ImageColor3 = if owned then OWNED_VIEW_COLOR else Color3.new(1, 1, 1)
		end
		local view = child(row, "drop_view")
		local shown = drop.kind == "Skin"
			and not pictured
			and view ~= nil
			and view:IsA("ViewportFrame")
			and CardKit.ShowTank(view, drop.id, TANK_DISTANCE)
		if view and view:IsA("ViewportFrame") then
			view.Visible = shown
			view.ImageColor3 = if owned then OWNED_VIEW_COLOR else Color3.new(1, 1, 1)
		end
		local name = child(row, "drop_name")
		setText(name, dropTitle(drop))
		if name and name:IsA("GuiObject") then
			local y = name.Position.Y
			name.Position = UDim2.new(if shown then NAME_AFTER_VIEW else NAME_START, 0, y.Scale, y.Offset)
		end
		local chance = child(row, "drop_odds")
		setText(chance, oddsText(odds[index]))
		if chance and chance:IsA("GuiObject") then
			chance.Visible = not owned
		end
		local stamp = child(row, "owned_text")
		if stamp and stamp:IsA("GuiObject") then
			stamp.Visible = owned
		end
	end
end

local render: () -> ()

local function paintVariantTabs(section: GuiObject, count: number, selected: number)
	local tabs = child(section, "variant_tabs")
	if not tabs or not tabs:IsA("GuiObject") then
		return
	end
	tabs.Visible = count > 1
	for index, name in VARIANT_TABS do
		local tab = child(tabs, name)
		if not tab or not tab:IsA("TextButton") then
			continue
		end
		local on = index == selected
		tab.BackgroundTransparency = if on then 0 else VARIANT_OFF_BACKGROUND
		tab.TextTransparency = if on then 0 else VARIANT_OFF_TEXT
		connect(tab, function()
			if variantOf[section.Name] == index then
				return
			end
			variantOf[section.Name] = index
			local list = child(section, "drops")
			if list and list:IsA("ScrollingFrame") then
				list.CanvasPosition = Vector2.zero
			end
			render()
			UiMotion.StaggerChildren(list)
		end)
	end
end

local function paintCrate(section: Instance?, crateIds: { string })
	if not section or not section:IsA("GuiObject") then
		return
	end
	local selected = math.clamp(variantOf[section.Name] or 1, 1, #crateIds)
	local crate = CrateConfig.Crates[crateIds[selected]]
	if not crate then
		section.Visible = false
		return
	end
	section.Visible = crate.enabled and premium.paidRandomAllowed == true
	setText(child(section, "title_text"), string.upper(crate.name))
	paintVariantTabs(section, #crateIds, selected)
	paintDrops(section, crate)
	local packs = crate.packs
	local buttons = named(child(section, "Button_frame"), "pack_button")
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
		local image = if medals then medalIcon else robuxIcon
		if icon and image then
			icon.Image = image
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
		setText(child(card, "amount_text"), `{Format.Comma(bundle.Medals)} MEDALS`)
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
		local glyph = child(card, "glyph_text")
		if glyph and glyph:IsA("TextLabel") then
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
				selectPage(CRATES_TAB)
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

function render()
	if not root or not root.Visible then
		return
	end
	cardJanitor:Cleanup()
	paintWarWeapons()
	for _, entry in CRATE_SECTIONS do
		paintCrate(child(cratesPage, entry.section), entry.crates)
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
	selectPage(if LobbyShopController:DailyReady() then DAILY_TAB else currentPage)
end

local function close()
	if root then
		root.Visible = false
	end
end

-- Opens the shop on its crates page (the lobby CRATES button).
function LobbyShopController:ShowCrates()
	currentPage = CRATES_TAB
	LobbyPanels.Open(PANEL_NAME)
	selectPage(CRATES_TAB)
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
	local crates = child(background, CRATES_PAGE)
	cratesPage = if crates and crates:IsA("GuiObject") then crates else nil
	local medalButton = child(child(child(crates, "medal_crate"), "Button_frame"), "pack_button")
	local robuxButton = child(child(child(crates, "war_crate"), "Button_frame"), "pack_button")
	local medalImage = medalButton and priceIcon(medalButton)
	local robuxImage = robuxButton and priceIcon(robuxButton)
	medalIcon = medalImage and medalImage.Image
	robuxIcon = robuxImage and robuxImage.Image
	for tabName in PAGES do
		local tab = child(child(frame, "Buttons"), tabName)
		if tab and tab:IsA("GuiButton") then
			tabButtons[tabName] = tab
			tabColors[tabName] = if tab:IsA("ImageButton") then tab.ImageColor3 else Color3.new(1, 1, 1)
			janitor:Add(tab.Activated:Connect(function()
				selectPage(tabName)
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
