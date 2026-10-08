--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local CrateConfig = require(ReplicatedStorage.Shared.Config.CrateConfig)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local PremiumShopConfig = require(ReplicatedStorage.Shared.Config.PremiumShopConfig)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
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
local SCROLL_SECONDS = 0.35
local DIM = 0.45
local CLAIM_POP = 1.25
local ASSETS = "Assets"
local TANK_MODELS = "TankModels"
local SHOWN_ATTRIBUTE = "ShownDrop"
local VIEW_FOV = 30
local TANK_YAW = math.rad(-30)
local TANK_DISTANCE = 1.55
local TANK_LIFT = 0.3
local TABS: { [string]: string } = {
	tab_weapons = "header_weapons",
	tab_explosions = "header_explosions",
	tab_skins = "header_skins",
	tab_daily = "header_daily",
	tab_medals = "header_medals",
}

type Daily = { day: number, claimed: number, canClaim: boolean, secondsLeft: number }
type PackFilter = "medals" | "robux" | "all"

-- Shop section -> crate and which of its packs it sells.
local CRATE_SECTIONS: { { section: string, crate: string, packs: PackFilter } } = {
	{ section = "medal_crate", crate = "Weapon", packs = "medals" },
	{ section = "war_crate", crate = "War", packs = "robux" },
	{ section = "blast_crate", crate = "Explosion", packs = "all" },
	{ section = "skin_crate", crate = "Skin", packs = "all" },
}

local LobbyShopController = {}

local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local root: GuiObject? = nil
local scroll: ScrollingFrame? = nil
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

local function named(parent: Instance?, name: string): { GuiObject }
	local list = {}
	if not parent then
		return list
	end
	for _, item in parent:GetChildren() do
		if item.Name == name and item:IsA("GuiObject") then
			table.insert(list, item)
		end
	end
	return list
end

local function scrollTo(header: Instance?)
	local frame = scroll
	if not frame or not header or not header:IsA("GuiObject") then
		return
	end
	local y = header.AbsolutePosition.Y - frame.AbsolutePosition.Y + frame.CanvasPosition.Y
	UiTheme.Tween(frame, SCROLL_SECONDS, { CanvasPosition = Vector2.new(0, math.max(0, y)) })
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
		local button = child(card, "but_button")
		setText(child(button, "coin_text"), if owned then "OWNED" else "WAR CRATE")
		local coin = child(button, "coin_icon")
		if coin and coin:IsA("GuiObject") then
			coin.Visible = false
		end
		dim(button, owned)
		connect(button, function()
			if not owned then
				scrollTo(child(scroll, "war_crate"))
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

local function paintCrate(section: Instance?, crate: CrateConfig.Crate?, filter: PackFilter)
	if not section or not section:IsA("GuiObject") then
		return
	end
	if not crate then
		section.Visible = false
		return
	end
	section.Visible = crate.enabled and premium.paidRandomAllowed == true
	setText(child(section, "title_text"), string.upper(crate.name))
	paintDrops(section, crate)
	local packs = {}
	for _, pack in crate.packs do
		local isMedals = pack.medals ~= nil
		if filter == "all" or (filter == "medals") == isMedals then
			table.insert(packs, pack)
		end
	end
	local buttons = named(child(section, "Button_frame"), "pack_button")
	for index, button in buttons do
		local pack = packs[index]
		button.Visible = pack ~= nil
		if not pack then
			continue
		end
		setText(child(button, "count_text"), if pack.count == 1 then "1 Crate" else `{pack.count} Crates`)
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

local function oddsText(percent: number): string
	local text = string.format("%.1f", percent)
	return (if string.sub(text, -2) == ".0" then string.sub(text, 1, -3) else text) .. "%"
end

-- Skins are shown as their tank model; a slot keeps its model while it still shows the same drop.
local function showTank(view: ViewportFrame, skinId: string): boolean
	if view:GetAttribute(SHOWN_ATTRIBUTE) == skinId then
		return true
	end
	view:SetAttribute(SHOWN_ATTRIBUTE, nil)
	for _, item in view:GetChildren() do
		if item:IsA("Model") or item:IsA("Camera") then
			item:Destroy()
		end
	end
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local source = assets and child(child(assets, TANK_MODELS), skinId)
	if not source or not source:IsA("Model") then
		return false
	end
	local model = source:Clone()
	model:PivotTo(CFrame.Angles(0, TANK_YAW, 0))
	model.Parent = view
	local box, size = model:GetBoundingBox()
	local reach = math.max(size.X, size.Y, size.Z)
	local camera = Instance.new("Camera")
	camera.FieldOfView = VIEW_FOV
	camera.CFrame = CFrame.lookAt(box.Position + Vector3.new(0, reach * TANK_LIFT, reach * TANK_DISTANCE), box.Position)
	camera.Parent = view
	view.CurrentCamera = camera
	view:SetAttribute(SHOWN_ATTRIBUTE, skinId)
	return true
end

local function dropTitle(drop: CrateConfig.Drop): string
	if drop.kind == "WeaponXp" and drop.amount then
		return `{Format.Comma(drop.amount)} XP`
	elseif drop.kind == "Medals" and drop.amount then
		return `{Format.Comma(drop.amount)} MEDALS`
	end
	return string.upper(drop.name)
end

-- The crate's slots preview what it can drop, most common first, each with the odds the server rolls.
local function paintDrops(section: Instance, crate: CrateConfig.Crate)
	local slots = named(child(section, "Card_Container"), "card")
	local odds = CrateConfig.Odds(crate.drops)
	for index, slot in slots do
		local drop = crate.drops[index]
		slot.Visible = drop ~= nil
		if not drop then
			continue
		end
		local view = child(slot, "drop_view")
		local shown = drop.kind == "Skin" and view ~= nil and view:IsA("ViewportFrame") and showTank(view, drop.id)
		if view and view:IsA("GuiObject") then
			view.Visible = shown
		end
		local title, name = child(slot, "drop_title"), child(slot, "drop_name")
		setText(title, dropTitle(drop))
		setText(name, string.upper(drop.name))
		if title and title:IsA("GuiObject") then
			title.Visible = not shown
		end
		if name and name:IsA("GuiObject") then
			name.Visible = shown
		end
		setText(child(slot, "drop_odds"), oddsText(odds[index]))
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

local function paintDays()
	local status = daily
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
		local text = day.text
		if isToday and status and status.canClaim then
			text = "CLAIM"
		elseif isToday and status then
			text = Format.Clock(math.max(0, status.secondsLeft - (os.clock() - dailyAt)))
		elseif done then
			text = "CLAIMED"
		end
		setText(label, string.upper(text))
		dim(button, not (isToday and status ~= nil and status.canClaim))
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
		local button = child(card, "claim_button")
		local label = button and button:FindFirstChildOfClass("TextLabel")
		setText(label, if owned then "OWNED" else "BLAST CRATE")
		dim(button, owned)
		connect(button, function()
			if not owned then
				scrollTo(child(scroll, "header_explosions"))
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
	end
end

local function render()
	if not root or not root.Visible then
		return
	end
	cardJanitor:Cleanup()
	paintWarWeapons()
	for _, entry in CRATE_SECTIONS do
		paintCrate(child(scroll, entry.section), CrateConfig.Crates[entry.crate], entry.packs)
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
	UiMotion.StaggerChildren(scroll)
end

local function close()
	if root then
		root.Visible = false
	end
end

-- Opens the shop at its first crate the player can buy (the lobby CRATES button).
function LobbyShopController:ShowCrates()
	LobbyPanels.Open(PANEL_NAME)
	task.defer(function()
		for _, entry in CRATE_SECTIONS do
			local section = child(scroll, entry.section)
			if section and section:IsA("GuiObject") and section.Visible then
				scrollTo(section)
				return
			end
		end
	end)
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
	local medalButton = child(child(child(list, "medal_crate"), "Button_frame"), "pack_button")
	local robuxButton = child(child(child(list, "war_crate"), "Button_frame"), "pack_button")
	local medalImage = medalButton and priceIcon(medalButton)
	local robuxImage = robuxButton and priceIcon(robuxButton)
	medalIcon = medalImage and medalImage.Image
	robuxIcon = robuxImage and robuxImage.Image
	for tabName, headerName in TABS do
		local tab = child(child(frame, "Buttons"), tabName)
		if tab and tab:IsA("GuiButton") then
			janitor:Add(tab.Activated:Connect(function()
				scrollTo(child(list, headerName))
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
