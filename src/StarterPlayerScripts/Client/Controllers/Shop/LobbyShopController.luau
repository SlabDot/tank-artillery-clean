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
local TextStyle = require(ReplicatedStorage.Shared.Util.TextStyle)
local PremiumShopConfig = require(ReplicatedStorage.Shared.Config.PremiumShopConfig)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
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
local MEDALS_TAB = "tab_medals"
local TAB_DIM = 0.35
local COUNTER_ROLL_SECONDS = 0.6
local CRATE_ROW = "crate_row"
-- An owned drop keeps its rarity card, darkened, with its picture faded under a green check.
local OWNED_DARKEN = 0.55
local OWNED_FADE = 0.5
-- A crate with more drops than card slots swaps one slot to another of its drops every few seconds.
local ROTATE_SECONDS = 2.2
local ROTATE_POP = 0.6
-- A bulk pack shows its saving only from this many percent up.
local MIN_SAVING = 5
local SAVING_COLOR = "#FFE246"
-- The list holds every section; a tab shows only its page: the sections from its headers up to the next header.
local TAB_HEADERS: { [string]: { string } } = {
	tab_crates = { "header_crates" },
	tab_weapons = { "header_weapons" },
	tab_explosions = { "header_explosions" },
	tab_skins = { "header_skins" },
	tab_daily = { "header_daily" },
	tab_medals = { "header_medals", "header_gamepasses" },
}

type Daily = { day: number, claimed: number, canClaim: boolean, secondsLeft: number }

-- A drop takes the weapon rarity with the same chance per roll (Common 15% ... Mythic 0.1%); its greyscale card is
-- tinted that rarity's colour.
local RARITY_FLOORS = { 10, 5, 2, 0.5, 0.2, 0 }
local TAB_POP = 1.08
local SKIN_TIER_ORDER: { [string]: number } = { Common = 1, Rare = 2, Epic = 3, Legendary = 4 }

local LobbyShopController = {}

local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local root: GuiObject? = nil
local scroll: ScrollingFrame? = nil
local tabButtons: { [string]: GuiObject } = {}
local tabColors: { [string]: Color3 } = {}
local litTab = ""
local currentPage = CRATES_TAB
local requestedPage: string? = nil
local pageOf: { [GuiObject]: string } = {}
local premium: { [string]: any } = {}
local ownedExplosions: { [string]: boolean } = {}
local daily: Daily? = nil
local stopIdle: (() -> ())? = nil
local claimPulses: { [GuiObject]: Tween } = {}
type DropSlots = { crate: CrateConfig.Crate, cards: { GuiObject }, shown: { number } }
local dropSlots: { [Instance]: DropSlots } = {}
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
	local lit = tabButtons[tab]
	if lit and root and root.Visible then
		UiMotion.Pop(lit, TAB_POP)
	end
	for name, button in tabButtons do
		local color = tabColors[name]
		if color and button:IsA("ImageButton") then
			button.ImageColor3 = if name == tab then color else color:Lerp(Color3.new(0, 0, 0), TAB_DIM)
		end
	end
end

-- Hides every section off the current page. Crate rows keep the visibility their paint gave them.
local function applyPage()
	for section, tab in pageOf do
		if tab ~= currentPage then
			section.Visible = false
		elseif section.Name ~= CRATE_ROW then
			section.Visible = true
		end
	end
end

local render: () -> ()

local function showPage(tab: string, animate: boolean)
	currentPage = tab
	lightTab(tab)
	if root and root.Visible then
		render()
	else
		applyPage()
	end
	local list = scroll
	if not list then
		return
	end
	list.CanvasPosition = Vector2.zero
	if animate then
		UiMotion.StaggerChildren(list)
		ShopMotion.Drops(list)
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

-- The War weapons, the only ones sold for Robux: bought directly (`PremiumShopConfig.WeaponProducts`) or won from
-- the War Crate, in the crate's order with its odds.
local function paintWarWeapons()
	local cards = named(child(scroll, "weapons_container"), "Weapon_image")
	local crate = CrateConfig.Crates.War
	local drops: { CrateConfig.Drop } = if crate then crate.drops else {}
	local odds = CrateConfig.Odds(drops)
	local index = 0
	for dropIndex, drop in drops do
		local weapon = WeaponConfig.Weapons[drop.id]
		if drop.kind ~= "Weapon" or not weapon then
			continue
		end
		index += 1
		local card = cards[index]
		if not card then
			break
		end
		local owned = ArenaArsenal.unlocked[drop.id] == true
		local plate = child(card, "name_label")
		for _, label in { "name_text", "name_shadow" } do
			setText(child(plate, label), string.upper(weapon.name))
		end
		local rarity = card:FindFirstChild("rarity_text", true)
		if rarity and rarity:IsA("TextLabel") then
			rarity.Text = string.upper(weapon.rarity)
			TextStyle.Apply(rarity, weapon.rarity)
		end
		if card:IsA("ImageLabel") then
			local color = ArenaArsenal.RarityColor(drop.id)
			card.ImageColor3 = if owned then color:Lerp(Color3.new(0, 0, 0), OWNED_DARKEN) else color
		end
		local fade = if owned then OWNED_FADE else 0
		local icon = child(card, "weapon_icon")
		local pictured = CardKit.Picture(icon, ImagesConfig.Weapon(drop.id))
		if icon and icon:IsA("ImageLabel") then
			icon.ImageTransparency = fade
		end
		local view = child(card, "weapon_view")
		if view and view:IsA("ViewportFrame") then
			view.Visible = not pictured and showWeapon(view, drop)
			view.ImageTransparency = fade
		end
		local chance = child(card, "odds_text")
		setText(chance, oddsText(odds[dropIndex]))
		if chance and chance:IsA("GuiObject") then
			chance.Visible = not owned
		end
		local check = child(card, "owned_check")
		if check and check:IsA("GuiObject") then
			check.Visible = owned
		end
		setText(child(card, "stat_text"), `{weapon.damage}-{weapon.maxDamage} DMG`)
		local button = child(card, "but_button")
		local offer = PremiumShopConfig.WeaponProducts[drop.id]
		local price = if offer then ShopText.RobuxAmount(offer.Product, offer.Robux) else ""
		setText(child(button, "price_text"), if owned then "OWNED" else price)
		local coin = child(button, "coin_icon")
		if coin and coin:IsA("GuiObject") then
			coin.Visible = not owned
		end
		dim(button, owned or offer == nil)
		connect(button, function()
			if not owned and offer then
				PromptProduct:Fire({ kind = "weapon", id = drop.id })
			end
		end)
	end
	for extra = index + 1, #cards do
		cards[extra].Visible = false
	end
end

local function paintDropCard(card: GuiObject, drop: CrateConfig.Drop, percent: number)
	local rank = rarityRank(percent)
	local owned = ownsDrop(drop)
	local color = WeaponConfig.Rarities[rank].color
	if card:IsA("ImageLabel") then
		card.ImageColor3 = if owned then color:Lerp(Color3.new(0, 0, 0), OWNED_DARKEN) else color
	end
	local fade = if owned then OWNED_FADE else 0
	local icon = child(card, "drop_icon")
	local render = if drop.kind == "Skin"
		then ImagesConfig.Skin(drop.id)
		elseif drop.kind == "Weapon" then ImagesConfig.Weapon(drop.id)
		elseif drop.kind == "Explosion" then ImagesConfig.Explosion(drop.id)
		else ""
	local pictured = CardKit.Picture(icon, render)
	if icon and icon:IsA("ImageLabel") then
		icon.ImageTransparency = fade
	end
	local view = child(card, "drop_view")
	local shown = false
	if view and view:IsA("ViewportFrame") and not pictured then
		shown = if drop.kind == "Skin" then CardKit.ShowTank(view, drop.id, TANK_DISTANCE) else showWeapon(view, drop)
	end
	if view and view:IsA("ViewportFrame") then
		view.Visible = shown
		view.ImageTransparency = fade
	end
	local glyph = child(card, "drop_glyph")
	if glyph and glyph:IsA("TextLabel") then
		local symbols, glyphColor = CardKit.BlastGlyphs(drop.id)
		glyph.Visible = drop.kind == "Explosion" and not pictured
		glyph.Text = symbols
		glyph.TextColor3 = glyphColor or Color3.new(1, 1, 1)
		glyph.TextTransparency = fade
	end
	setText(child(card, "drop_name"), dropTitle(drop))
	local chance = child(card, "drop_odds")
	setText(chance, oddsText(percent))
	if chance and chance:IsA("TextLabel") then
		chance.Visible = not owned
	end
	for _, name in { "owned_text", "owned_check" } do
		local mark = child(card, name)
		if mark and mark:IsA("GuiObject") then
			mark.Visible = owned
		end
	end
end

-- Each crate shows what it can drop with the odds the server rolls, most common first, in its authored card slots;
-- a crate with more drops than slots rotates them (see rotateDrops).
local function paintDrops(row: Instance, crate: CrateConfig.Crate)
	local cards = named(child(row, "drops"), "drop_card")
	local kept = dropSlots[row]
	local slots: DropSlots
	if kept and kept.crate == crate and #kept.cards == #cards then
		slots = kept
	else
		local shown = {}
		for index = 1, math.min(#cards, #crate.drops) do
			shown[index] = index
		end
		slots = { crate = crate, cards = cards, shown = shown }
		dropSlots[row] = slots
	end
	local odds = CrateConfig.Odds(crate.drops)
	for slot, card in cards do
		local index = slots.shown[slot]
		card.LayoutOrder = slot
		card.Visible = index ~= nil
		if index then
			paintDropCard(card, crate.drops[index], odds[index])
		end
	end
end

local function rotateDrops()
	for _, slots in dropSlots do
		local drops = slots.crate.drops
		if #drops <= #slots.shown then
			continue
		end
		local showing: { [number]: boolean } = {}
		for _, index in slots.shown do
			showing[index] = true
		end
		local hidden = {}
		for index in drops do
			if not showing[index] then
				table.insert(hidden, index)
			end
		end
		local slot = math.random(#slots.shown)
		local card = slots.cards[slot]
		local index = hidden[math.random(#hidden)]
		slots.shown[slot] = index
		if card and card.Visible then
			paintDropCard(card, drops[index], CrateConfig.Odds(drops)[index])
			UiMotion.Pop(card, ROTATE_POP)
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
	for _, label in { "title_text", "title_shadow" } do
		setText(child(row, label), string.upper(crate.name))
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
			if medals then Format.Comma(medals) else ShopText.RobuxAmount(pack.product :: string, pack.robux or 0)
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
		for _, label in { "name_text", "name_shadow" } do
			setText(child(card, label), string.upper(bundle.Name))
		end
		for _, label in { "amount_text", "amount_shadow" } do
			setText(child(card, label), Format.Comma(bundle.Medals))
		end
		local button = child(card, "buy_button")
		setText(child(button, "price_text"), ShopText.RobuxAmount(bundle.Product, bundle.Robux))
		local buy = function()
			PromptProduct:Fire({ kind = "medals", id = id })
		end
		connect(button, buy)
		connect(child(card, "hit_button"), buy)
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
	if typeof(color) ~= "Color3" then
		return
	end
	-- Cards and buttons on art take the colour as a tint; plain frames as their background.
	local art = target :: any
	if (target:IsA("ImageLabel") or target:IsA("ImageButton")) and art.Image ~= "" then
		art.ImageColor3 = color
	else
		art.BackgroundColor3 = color
	end
end

-- A day's reward art: the `Icon_<Keys|item id>` attribute on `days`, else its `Icon_Default`.
local function dayIcon(days: Instance?, day: RewardsConfig.Day): string
	local grant = day.grants[1]
	local key = if grant and grant.kind == "Item" and grant.id then grant.id elseif grant then grant.kind else "Default"
	local art = days and (days:GetAttribute(`Icon_{key}`) or days:GetAttribute("Icon_Default"))
	return if type(art) == "string" then art else ""
end

-- A claimable day's CLAIM swells gently. Its label, not the button: the button's own scale is its hover.
local function pulseClaim(label: GuiObject, ready: boolean)
	local pulse = claimPulses[label]
	if ready and not pulse then
		claimPulses[label] = UiMotion.Breathe(label)
	elseif not ready and pulse then
		pulse:Cancel()
		claimPulses[label] = nil
		local scale = label:FindFirstChildOfClass("UIScale")
		if scale then
			scale.Scale = 1
		end
	end
end

local function paintTimer(status: Daily?)
	local timer = scroll and scroll:FindFirstChild("timer_text", true)
	if not timer or not timer:IsA("TextLabel") then
		return
	end
	local pill = timer.Parent
	if pill and pill:IsA("GuiObject") then
		pill.Visible = status ~= nil
	end
	if not status then
		return
	end
	local text = if status.canClaim
		then "REWARD READY!"
		else `NEXT IN {Format.Clock(math.max(0, status.secondsLeft - (os.clock() - dailyAt)))}`
	timer.Text = text
	setText(pill and pill:FindFirstChild("timer_shadow"), text)
end

local function paintDays()
	local status = daily
	local days = child(scroll, "days")
	paintTimer(status)
	for index, day in RewardsConfig.Daily.Days do
		local card = scroll and scroll:FindFirstChild(`day_{index}`, true)
		if not card then
			continue
		end
		setText(child(card, "day_text"), `DAY {index}`)
		setText(child(card, "reward_text"), string.upper(day.text))
		local icon = child(card, "reward_icon")
		if icon and icon:IsA("ImageLabel") then
			icon.Image = dayIcon(days, day)
		end
		local button = child(card, "claim_button")
		local label = button and button:FindFirstChildOfClass("TextLabel")
		local isToday = status ~= nil and status.day == index
		local done = status ~= nil and index <= status.claimed
		local ready = isToday and status ~= nil and status.canClaim
		local check = child(card, "owned_check")
		if check and check:IsA("GuiObject") then
			check.Visible = done
		end
		if icon and icon:IsA("ImageLabel") then
			icon.ImageTransparency = if done then OWNED_FADE else 0
		end
		local text = "LOCKED"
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
		if label then
			pulseClaim(label, ready)
		end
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

-- The paid explosions, bought directly (`PremiumShopConfig.ExplosionProducts`) or won from the Premium Blast Crate;
-- each card takes its explosion's fireball colour.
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
		local plate = child(card, "name_label")
		for _, label in { "name_text", "name_shadow" } do
			setText(child(plate, label), string.upper(explosion.name))
		end
		local color = if explosion.palette then explosion.palette.fireball else nil
		if color and card:IsA("ImageLabel") then
			card.ImageColor3 = if owned then color:Lerp(Color3.new(0, 0, 0), OWNED_DARKEN) else color
		end
		local fade = if owned then OWNED_FADE else 0
		local icon = child(card, "explosion_icon")
		local pictured = CardKit.Picture(icon, ImagesConfig.Explosion(explosion.id))
		if icon and icon:IsA("ImageLabel") then
			icon.ImageTransparency = fade
		end
		local glyph = child(card, "glyph_text")
		if glyph and glyph:IsA("TextLabel") then
			glyph.Visible = not pictured
			local text, glyphColor = CardKit.BlastGlyphs(explosion.id)
			glyph.Text = text
			glyph.TextColor3 = glyphColor or glyph.TextColor3
			glyph.TextTransparency = fade
		end
		local check = child(card, "owned_check")
		if check and check:IsA("GuiObject") then
			check.Visible = owned
		end
		local offer = PremiumShopConfig.ExplosionProducts[explosion.id]
		local button = child(card, "claim_button")
		local price = if offer then ShopText.RobuxAmount(offer.Product, offer.Robux) else ""
		setText(child(button, "price_text"), if owned then "OWNED" else price)
		local coin = child(button, "coin_icon")
		if coin and coin:IsA("GuiObject") then
			coin.Visible = not owned
		end
		dim(button, owned or offer == nil)
		connect(button, function()
			if not owned and offer then
				PromptProduct:Fire({ kind = "explosion", id = explosion.id })
			end
		end)
	end
	for extra = index + 1, #cards do
		cards[extra].Visible = false
	end
end

-- icon is an image id, or an `Icon_<key>` attribute name on the card's `rewards` row.
type OfferReward = { icon: string, label: string, count: string }

local function fillOffer(card: Instance, name: string, rewards: { OfferReward }, price: string, onBuy: (() -> ())?)
	local plate = child(card, "name_label")
	for _, label in { "name_text", "name_shadow" } do
		setText(child(plate, label), string.upper(name))
	end
	local row = child(card, "rewards")
	for index, tile in named(row, "reward_tile") do
		local reward = rewards[index]
		tile.Visible = reward ~= nil
		if not reward then
			continue
		end
		local image = row:GetAttribute(`Icon_{reward.icon}`)
		CardKit.Picture(child(tile, "reward_icon"), if type(image) == "string" then image else reward.icon)
		setText(child(tile, "reward_label"), reward.label)
		for _, label in { "count_text", "count_shadow" } do
			setText(child(tile, label), reward.count)
		end
	end
	local button = child(card, "buy_button")
	setText(child(button, "price_text"), price)
	local coin = child(button, "coin_icon")
	if coin and coin:IsA("GuiObject") then
		coin.Visible = tonumber((string.gsub(price, ",", ""))) ~= nil
	end
	dim(button, onBuy == nil)
	if onBuy then
		connect(button, onBuy)
		connect(child(card, "hit_button"), onBuy)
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
		local selling = vip.Id > 0 and not owned
		local buy = function()
			PromptGamepass:Fire({ key = "VIP" })
		end
		local price = if owned then "OWNED" else Format.Comma(vip.Robux)
		local rewards: { OfferReward } = {
			{ icon = ImagesConfig.Skin(vip.Skin), label = "Skin!", count = "x1" },
			{ icon = "Medals", label = "Medals!", count = `{vip.CurrencyMultiplier}x` },
			{ icon = "Tag", label = "Chat Tag!", count = "VIP" },
		}
		fillOffer(cards[1], vip.Display.Name, rewards, price, if selling then buy else nil)
		CardKit.SkinIcon(child(cards[1], "offer_art"), vip.Skin)
	end
	local starter = PremiumShopConfig.Products.StarterPack
	if cards[2] and starter then
		local rewards: { OfferReward } = { { icon = "Medals", label = "Medals!", count = Format.Comma(starter.Grant.Medals) } }
		for key, count in starter.Grant.Items do
			local itemId = tostring(key)
			local item = CrateConfig.Items[itemId]
			table.insert(rewards, { icon = itemId, label = `{if item then item.name else itemId}!`, count = `x{count}` })
		end
		local price = ShopText.RobuxAmount("StarterPack", starter.Robux or 0)
		fillOffer(cards[2], "Starter Pack", rewards, price, function()
			PromptProduct:Fire({ key = "StarterPack" })
		end)
	end
end

-- The skins sold for Robux, rarest first.
local function skinOrder(): { SkinConfig.Skin }
	local skins = {}
	for _, skin in SkinConfig.Skins do
		if PremiumShopConfig.SkinProducts[skin.id] then
			table.insert(skins, skin)
		end
	end
	local rank: { [SkinConfig.Skin]: number } = {}
	for index, skin in SkinConfig.Skins do
		rank[skin] = index
	end
	table.sort(skins, function(a, b)
		local ta, tb = SKIN_TIER_ORDER[a.tier] or 0, SKIN_TIER_ORDER[b.tier] or 0
		if ta ~= tb then
			return ta > tb
		end
		return rank[a] < rank[b]
	end)
	return skins
end

local function paintSkins()
	local section = child(scroll, "skins")
	local cards = named(section, "offer_card")
	local template = cards[1]
	if not template then
		return
	end
	local skins = skinOrder()
	-- The authored section holds sample cards; one card per skin is cloned from the first.
	for index = #cards + 1, #skins do
		local copy = template:Clone()
		copy.Parent = section
		table.insert(cards, copy)
	end
	local ownedSkins = if type(premium.ownedSkins) == "table" then premium.ownedSkins else {}
	for index, card in cards do
		local skin = skins[index]
		card.LayoutOrder = template.LayoutOrder + index
		card.Visible = skin ~= nil
		if not skin then
			continue
		end
		local id = skin.id
		local offer = PremiumShopConfig.SkinProducts[id]
		local owned = ownedSkins[id] == true
		local plate = child(card, "name_label")
		for _, label in { "name_text", "name_shadow" } do
			setText(child(plate, label), string.upper(skin.name))
		end
		local tierText = card:FindFirstChild("tier_text", true)
		if tierText and tierText:IsA("TextLabel") then
			tierText.Text = string.upper(skin.tier)
			TextStyle.Apply(tierText, skin.tier)
		end
		if card:IsA("ImageLabel") then
			local color = SkinConfig.TierColors[skin.tier] or card.ImageColor3
			card.ImageColor3 = if owned then color:Lerp(Color3.new(0, 0, 0), OWNED_DARKEN) else color
		end
		local fade = if owned then OWNED_FADE else 0
		local icon = child(card, "skin_icon")
		local pictured = CardKit.SkinIcon(icon, id)
		if icon and icon:IsA("ImageLabel") then
			icon.ImageTransparency = fade
		end
		local view = child(card, "skin_view")
		local modelled = not pictured
			and view ~= nil
			and view:IsA("ViewportFrame")
			and CardKit.ShowTank(view, id, TANK_DISTANCE)
		if view and view:IsA("ViewportFrame") then
			view.Visible = modelled
			view.ImageTransparency = fade
		end
		local check = child(card, "owned_check")
		if check and check:IsA("GuiObject") then
			check.Visible = owned
		end
		local button = child(card, "buy_button")
		local tier = if offer then PremiumShopConfig.SkinTiers[offer.Tier] else nil
		local price = if offer then ShopText.RobuxAmount(offer.Product, if tier then tier.Robux else 0) else ""
		setText(child(button, "price_text"), if owned then "OWNED" else price)
		local coin = child(button, "coin_icon")
		if coin and coin:IsA("GuiObject") then
			coin.Visible = not owned
		end
		dim(button, owned)
		connect(button, function()
			if not owned and offer then
				PromptProduct:Fire({ kind = "skin", id = id })
			end
		end)
	end
end

function render()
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
	applyPage()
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
	local page = requestedPage or (if LobbyShopController:DailyReady() then DAILY_TAB else currentPage)
	requestedPage = nil
	showPage(page, false)
	UiMotion.StaggerChildren(scroll)
	if scroll then
		ShopMotion.Drops(scroll)
	end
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
	requestedPage = CRATES_TAB
	LobbyPanels.Open(PANEL_NAME)
	FunnelStep:Fire({ funnel = "Crate", step = "CratesShown" })
end

-- The button that buys one `crateId` crate (its first pack), while its card is showing; for the lobby guide.
function LobbyShopController:PackButton(crateId: string): GuiObject?
	for _, row in named(scroll, CRATE_ROW) do
		if row:GetAttribute("CrateId") == crateId and row.Visible then
			return named(child(row, "Button_frame"), "pack_button")[1]
		end
	end
	return nil
end

-- Opens the shop at today's daily reward (the top bar's DAILY icon).
function LobbyShopController:ShowDaily()
	requestedPage = DAILY_TAB
	LobbyPanels.Open(PANEL_NAME)
end

local function mapPages(list: ScrollingFrame)
	local tabOfHeader: { [string]: string } = {}
	for tab, headers in TAB_HEADERS do
		for _, header in headers do
			tabOfHeader[header] = tab
		end
	end
	local sections = {}
	for _, item in list:GetChildren() do
		if item:IsA("GuiObject") then
			table.insert(sections, item)
		end
	end
	table.sort(sections, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	local tab = CRATES_TAB
	for _, section in sections do
		tab = tabOfHeader[section.Name] or tab
		pageOf[section] = tab
	end
end

-- The panel art is 9-sliced so the window can be wide; its header keeps the art's proportions at any height.
local function fitArt(art: Instance?)
	if not art or not art:IsA("ImageLabel") then
		return
	end
	local fraction, pixels = art:GetAttribute("HeaderFraction"), art:GetAttribute("HeaderPixels")
	if type(fraction) ~= "number" or type(pixels) ~= "number" or pixels <= 0 then
		return
	end
	local function fit()
		art.SliceScale = math.max(0.01, art.AbsoluteSize.Y * fraction / pixels)
	end
	janitor:Add(art:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit), "Disconnect")
	fit()
end

-- The add button jumps to the Medals page.
-- 9-sliced card art keeps its corners the same size at any card size (`ArtWidth` is the art's width in pixels).
local function fitSlices(list: Instance)
	for _, item in list:GetDescendants() do
		local width = item:GetAttribute("ArtWidth")
		if item:IsA("ImageLabel") and type(width) == "number" and width > 0 then
			local function fit()
				item.SliceScale = math.max(0.01, item.AbsoluteSize.X / width)
			end
			janitor:Add(item:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit), "Disconnect")
			fit()
		end
	end
end

local function bindMedalAdd(counter: Instance?)
	local add = counter and counter:FindFirstChild("add_button")
	if add and add:IsA("GuiButton") then
		janitor:Add(add.Activated:Connect(function()
			showPage(MEDALS_TAB, true)
		end), "Disconnect")
	end
end

local function bindMedals(data: Instance)
	local counter = root and root:FindFirstChild("medal_counter", true)
	bindMedalAdd(counter)
	local background = counter and counter:FindFirstChild("number_background")
	local label = background and background:FindFirstChild("number_text")
	local medals = data:WaitForChild("Medals", 10)
	if not background or not background:IsA("GuiObject") or not label or not label:IsA("TextLabel") then
		return
	end
	if not medals or not medals:IsA("NumberValue") then
		return
	end
	local shown = janitor:Add(Instance.new("NumberValue"), "Destroy") :: NumberValue
	janitor:Add(shown.Changed:Connect(function(value: number)
		label.Text = Format.Comma(math.floor(value + 0.5))
	end), "Disconnect")
	shown.Value = medals.Value
	label.Text = Format.Comma(medals.Value)
	local last = medals.Value
	janitor:Add(medals.Changed:Connect(function(value: number)
		TweenService:Create(shown, TweenInfo.new(COUNTER_ROLL_SECONDS), { Value = value }):Play()
		if value > last and root and root.Visible then
			UiMotion.Pop(background)
			Sfx.Play("UI_Pop")
		end
		last = value
	end), "Disconnect")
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
	local padding = list:FindFirstChildOfClass("UIPadding")
	if layout then
		local function fit()
			local edges = if padding then padding.PaddingTop.Offset + padding.PaddingBottom.Offset else 0
			list.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + edges)
		end
		janitor:Add(layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit), "Disconnect")
		fit()
	end
	mapPages(list)
	applyPage()
	fitArt(background)
	fitSlices(list)
	ShopMotion.Cards(list)
	for tabName in TAB_HEADERS do
		local tab = child(child(frame, "Buttons"), tabName)
		if tab and tab:IsA("GuiButton") then
			tabButtons[tabName] = tab
			tabColors[tabName] = if tab:IsA("ImageButton") then tab.ImageColor3 else Color3.new(1, 1, 1)
			janitor:Add(tab.Activated:Connect(function()
				showPage(tabName, true)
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
	ClientReady.BindPlayerData(bindMedals)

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
	task.spawn(function()
		while running do
			task.wait(ROTATE_SECONDS)
			if root and root.Visible and currentPage == CRATES_TAB then
				rotateDrops()
			end
		end
	end)

	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
		tabs = function(step: number)
			local ids = {}
			for name, button in tabButtons do
				if button.Visible then
					table.insert(ids, name)
				end
			end
			table.sort(ids, function(a, b)
				return tabButtons[a].AbsolutePosition.X < tabButtons[b].AbsolutePosition.X
			end)
			local nextTab = LobbyPanels.Step(ids, currentPage, step)
			if nextTab ~= currentPage then
				showPage(nextTab, true)
			end
		end,
	})
end

return LobbyShopController
