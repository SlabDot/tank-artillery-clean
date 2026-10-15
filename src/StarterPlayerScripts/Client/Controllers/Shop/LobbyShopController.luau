--!strict
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local LobbyPanels = require("../Lobby/LobbyPanels")
local ArenaArsenal = require("../Arena/View/ArenaArsenal")
local UiMotion = require("../Core/Ui/UiMotion")
local ShopCards = require("./Views/ShopCards")
local ShopCrates = require("./Views/ShopCrates")
local ShopDaily = require("./Views/ShopDaily")
local ShopKit = require("./Views/ShopKit")
local ShopMotion = require("./Views/ShopMotion")
local ShopOffers = require("./Views/ShopOffers")
local ShopText = require("./Views/ShopText")

local ShopSnapshot = Packet("ShopSnapshot")
local RequestShop = Packet("RequestShop")
local FunnelStep = Packet("FunnelStep")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local ArsenalSnapshot = Packet("ArsenalSnapshot")
local RequestArsenal = Packet("RequestArsenal")
local DailyRewardUpdate = Packet("DailyRewardUpdate")
local RequestDailyRewardData = Packet("RequestDailyRewardData")
local OpenCrate = Packet("OpenCrate")
local PromptProduct = Packet("PromptProduct")
local CrateResult = Packet("CrateResult")
local BuyWithMedals = Packet("BuyWithMedals")
local BuyWithMedalsResult = Packet("BuyWithMedalsResult")

local PANEL_NAME = "Shop"
local GUI_NAME = "LobbyShop"
local ROOT_NAME = "Shop"
local CLAIM_POP = 1.25
local CRATES_TAB = "tab_crates"
local DAILY_TAB = "tab_daily"
local MEDALS_TAB = "tab_medals"
local MEDALS_HEADER = "header_medals"
local TAB_DIM = 0.35
local TAB_POP = 1.08
local COUNTER_ROLL_SECONDS = 0.6
-- A crate with more drops than card slots swaps one slot to another of its drops every few seconds.
local ROTATE_SECONDS = 2.2
local SCROLL_SECONDS = 0.35
-- While the panel pops open its scale changes, which moves every row on the canvas; the scroll is held on its
-- target until the pop has settled.
local PIN_SECONDS = 0.45
local HIGHLIGHT_STEP = 0.06
-- How far below the top of the list a header may sit and still count as the section being read.
local FOLLOW_SLACK = 40
-- A failed medal crate only sends the player to BUY MEDALS when it answers a purchase made this recently.
local MEDAL_REPLY_SECONDS = 5
local NO_MEDALS = { NeedMedals = true, CannotAfford = true }
local NOT_ENOUGH_MEDALS = "Not enough Medals"
-- Each list item carries the `_Page` of its section. An account that can open crates (PolicyService) sees the crates;
-- one that can't sees the crate-free sections instead, where it buys the drops outright.
local PAGE_ATTRIBUTE = "_Page"
local CRATE_PAGE = "c"
local CRATE_FREE_PAGES: { [string]: boolean } = { w = true, e = true, s = true }
local CRATE_FREE_TABS: { [string]: boolean } = { tab_weapons = true, tab_explosions = true, tab_skins = true }
local CRATE_FREE_HOME = "tab_weapons"
-- The tab row's grid shares its width among the tabs shown (four, or six without crates), each at most this share,
-- so four tabs are not drawn at the size six need.
local TAB_MAX_SHARE = 0.24
-- The list holds every section; a tab scrolls to the first of its headers and lights while its sections are on top.
local TAB_HEADERS: { [string]: { string } } = {
	tab_crates = { "header_crates" },
	tab_weapons = { "header_weapons" },
	tab_explosions = { "header_explosions" },
	tab_skins = { "header_skins" },
	tab_daily = { "header_daily" },
	tab_offers = { "header_gamepasses" },
	tab_medals = { "header_medals" },
}
local SECTION_TABS: { [string]: string } = {
	crates = CRATES_TAB,
	weapons = "tab_weapons",
	explosions = "tab_explosions",
	skins = "tab_skins",
	daily = DAILY_TAB,
	offers = "tab_offers",
	medals = MEDALS_TAB,
}
local KIND_SECTIONS: { [string]: string } = {
	Crate = "crates",
	Weapon = "weapons",
	Explosion = "explosions",
	Skin = "skins",
}

-- Where to scroll: a tab's first header, or a `target` inside the list (centred), then a pulse on `highlight`.
type Focus = { tab: string, target: GuiObject?, centre: boolean?, highlight: { GuiObject }? }

local LobbyShopController = {}

local log = Log.new("LobbyShopController")
local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local root: GuiObject? = nil
local scroll: ScrollingFrame? = nil
local state: ShopKit.State? = nil
local tabButtons: { [string]: GuiObject } = {}
local tabColors: { [string]: Color3 } = {}
local litTab = ""
local currentPage = CRATES_TAB
local requested: (() -> Focus)? = nil
local tabHeaders: { [string]: GuiObject } = {}
local scrolling = false
local scrollToken = 0
local stopIdle: (() -> ())? = nil
local medalBalance: NumberValue? = nil
local medalRequestAt = -math.huge
local policyShown: boolean? = nil

local function child(parent: Instance?, name: string): any
	return parent and parent:FindFirstChild(name)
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

-- Where an item sits on the canvas, independent of the current scroll.
local function canvasY(list: ScrollingFrame, item: GuiObject): number
	return item.AbsolutePosition.Y - list.AbsolutePosition.Y + list.CanvasPosition.Y
end

local function focusPosition(list: ScrollingFrame, focus: Focus): Vector2?
	local target = focus.target or tabHeaders[focus.tab]
	if not target then
		return nil
	end
	local y = canvasY(list, target)
	if focus.centre then
		y += (target.AbsoluteSize.Y - list.AbsoluteWindowSize.Y) / 2
	end
	local maxY = math.max(0, list.AbsoluteCanvasSize.Y - list.AbsoluteWindowSize.Y)
	return Vector2.new(0, math.clamp(y, 0, maxY))
end

local function highlight(focus: Focus, delay: number)
	local items: { GuiObject } = focus.highlight or {}
	for index, item in items do
		ShopMotion.Highlight(item, delay + (index - 1) * HIGHLIGHT_STEP)
	end
end

-- Animated when the panel is already open; a panel that is only now opening is held on its target instead.
local function showFocus(focus: Focus, animate: boolean)
	local list = scroll
	currentPage = focus.tab
	lightTab(focus.tab)
	if not list then
		return
	end
	scrollToken += 1
	local token = scrollToken
	scrolling = true
	if animate then
		local target = focusPosition(list, focus)
		if not target then
			scrolling = false
			return
		end
		local tween = TweenService:Create(list, TweenInfo.new(SCROLL_SECONDS, Enum.EasingStyle.Quad), { CanvasPosition = target })
		tween.Completed:Once(function()
			if token == scrollToken then
				scrolling = false
			end
		end)
		tween:Play()
		highlight(focus, SCROLL_SECONDS)
		return
	end
	local started = os.clock()
	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function()
		local target = focusPosition(list, focus)
		if target then
			list.CanvasPosition = target
		end
		if token ~= scrollToken or os.clock() - started >= PIN_SECONDS then
			connection:Disconnect()
			if token == scrollToken then
				scrolling = false
			end
		end
	end)
	highlight(focus, PIN_SECONDS)
end

-- Lights the tab whose section the player has scrolled to.
local function followScroll()
	local list = scroll
	if scrolling or not list then
		return
	end
	local best, bestY = currentPage, -math.huge
	for tab, header in tabHeaders do
		if not header.Visible then
			continue
		end
		local y = canvasY(list, header)
		if y <= list.CanvasPosition.Y + FOLLOW_SLACK and y > bestY then
			best, bestY = tab, y
		end
	end
	currentPage = best
	lightTab(best)
end

local function showPage(tab: string, animate: boolean)
	showFocus({ tab = tab }, animate)
end

local function cratesAllowed(): boolean
	return state ~= nil and state.premium.paidRandomAllowed == true
end

-- The home tab of whichever shop this account sees, when `tab` is one it doesn't.
local function shownTab(tab: string): string
	local button = tabButtons[tab]
	if not button or button.Visible then
		return tab
	end
	return if cratesAllowed() then CRATES_TAB else CRATE_FREE_HOME
end

local function fitTabs()
	local row: Instance? = nil
	local shown = 0
	for _, button in tabButtons do
		row = button.Parent
		if button.Visible then
			shown += 1
		end
	end
	local grid = row and row:FindFirstChildOfClass("UIGridLayout")
	if not grid or shown == 0 then
		return
	end
	local width = math.min(TAB_MAX_SHARE, (1 - grid.CellPadding.X.Scale * (shown - 1)) / shown)
	grid.CellSize = UDim2.new(width, 0, grid.CellSize.Y.Scale, grid.CellSize.Y.Offset)
end

local function applyPolicy()
	local list = scroll
	local allowed = cratesAllowed()
	if not list or policyShown == allowed then
		return
	end
	policyShown = allowed
	for _, item in list:GetChildren() do
		local page = tostring(item:GetAttribute(PAGE_ATTRIBUTE))
		if not item:IsA("GuiObject") then
			continue
		elseif page == CRATE_PAGE and item.Name ~= ShopCrates.ROW_NAME then
			item.Visible = allowed
		elseif CRATE_FREE_PAGES[page] then
			item.Visible = not allowed
		end
	end
	for name, button in tabButtons do
		if name == CRATES_TAB then
			button.Visible = allowed
		elseif CRATE_FREE_TABS[name] then
			button.Visible = not allowed
		end
	end
	fitTabs()
	currentPage = shownTab(currentPage)
end

local function render()
	local shop = state
	applyPolicy()
	if not shop or not root or not root.Visible then
		return
	end
	cardJanitor:Cleanup()
	table.clear(shop.items)
	ShopCards.PaintWeapons(shop)
	ShopCrates.Paint(shop)
	ShopOffers.PaintBundles(shop)
	ShopDaily.Bind(shop)
	ShopDaily.Paint(shop)
	ShopCards.PaintExplosions(shop)
	ShopOffers.PaintGamepasses(shop)
	ShopCards.PaintSkins(shop)
end

-- Today's daily reward is ready (the lobby HUD shows a dot on SHOP).
function LobbyShopController:DailyReady(): boolean
	local status = state and state.daily
	return status ~= nil
		and state ~= nil
		and (status.canClaim or status.secondsLeft - (os.clock() - state.dailyAt) <= 0)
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
	local resolve = requested
	requested = nil
	render()
	local focus = if resolve
		then resolve()
		else { tab = if LobbyShopController:DailyReady() then DAILY_TAB else currentPage }
	showFocus(focus, false)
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
	ShopMotion.Rest()
	if root then
		root.Visible = false
	end
end

-- Scrolls an open shop to the focus, or opens the shop on it.
local function show(resolve: () -> Focus)
	if LobbyPanels.Current() == PANEL_NAME and root and root.Visible then
		showFocus(resolve(), true)
		return
	end
	requested = resolve
	LobbyPanels.Open(PANEL_NAME)
end

local function sectionFocus(section: string): Focus
	if section == "medals" then
		local header = scroll and scroll:FindFirstChild(MEDALS_HEADER)
		return {
			tab = MEDALS_TAB,
			target = if header and header:IsA("GuiObject") then header else nil,
			highlight = if scroll then ShopOffers.Bundles(scroll) else nil,
		}
	end
	return { tab = shownTab(SECTION_TABS[section] or CRATES_TAB) }
end

local function itemFocus(kind: string, id: string): Focus
	local list = scroll
	local section = KIND_SECTIONS[kind]
	if not list or not section then
		return sectionFocus(section or "crates")
	end
	local card = state and state.items[`{kind}:{id}`]
	if card and card.Visible then
		return { tab = shownTab(SECTION_TABS[section]), target = card, centre = true, highlight = { card } }
	end
	local row = if kind == "Crate" then ShopCrates.Row(list, id) else ShopCrates.RowDropping(list, kind, id)
	if row then
		return { tab = CRATES_TAB, target = row, centre = true, highlight = { row } }
	end
	return sectionFocus(section)
end

-- Opens the shop at its crates (the lobby CRATES button).
function LobbyShopController:ShowCrates()
	show(function()
		return sectionFocus("crates")
	end)
	FunnelStep:Fire({ funnel = "Crate", step = "CratesShown" })
end

-- Opens the shop at today's daily reward (the top bar's DAILY icon).
function LobbyShopController:ShowDaily()
	show(function()
		return sectionFocus("daily")
	end)
end

-- section: "crates" | "weapons" | "explosions" | "skins" | "daily" | "offers" | "medals"
function LobbyShopController:ShowSection(section: string)
	show(function()
		return sectionFocus(section)
	end)
end

function LobbyShopController:ShowMedals()
	LobbyShopController:ShowSection("medals")
end

-- kind: "Skin" | "Weapon" | "Explosion" | "Crate". Scrolls to the card that sells the item, else to a crate that
-- drops it, else to its section.
function LobbyShopController:ShowItem(kind: string, id: string)
	show(function()
		return itemFocus(kind, id)
	end)
end

-- The button that buys one `crateId` crate (its first pack), while its card is showing; for the lobby guide.
function LobbyShopController:PackButton(crateId: string): GuiObject?
	local row = ShopCrates.Row(scroll, crateId)
	return if row then ShopKit.Named(child(row, "Button_frame"), "pack_button")[1] else nil
end

local function notEnoughMedals()
	local notifications = Loader.NotificationController
	if notifications then
		notifications:Show(ShopText.Reason("NeedMedals"), "error")
	end
	LobbyShopController:ShowMedals()
end

-- The server stays the judge; a balance known to be short skips the round trip and goes straight to BUY MEDALS.
local function buyMedalPack(crate: CrateConfig.Crate, pack: CrateConfig.Pack)
	local cost = pack.medals or 0
	if medalBalance and medalBalance.Value < cost then
		notEnoughMedals()
		return
	end
	local reveal = Loader.RewardRevealController
	if reveal and not reveal:TryOpen() then
		return
	end
	medalRequestAt = os.clock()
	OpenCrate:Fire({ crateId = crate.id, count = pack.count, medals = true })
end

-- Buys a crate drop outright for Medals, for an account that can't open crates, from the garage's BUY button (the
-- shop itself sells those accounts Robux items only). The server checks the policy, price and ownership again.
function LobbyShopController:BuyWithMedals(kind: string, id: string, price: number)
	if medalBalance and medalBalance.Value < price then
		notEnoughMedals()
		return
	end
	medalRequestAt = os.clock()
	BuyWithMedals:Fire({ kind = kind, id = id })
end

local function onMedalBuy(data: any)
	if type(data) ~= "table" then
		return
	end
	if data.ok == true then
		Sfx.Play("UI_Pop")
		RequestShop:Fire({})
		RequestCosmetics:Fire({})
		RequestArsenal:Fire({})
		return
	end
	local reason = tostring(data.reason or "Couldn't buy that")
	if reason == NOT_ENOUGH_MEDALS and os.clock() - medalRequestAt <= MEDAL_REPLY_SECONDS then
		notEnoughMedals()
		return
	end
	local notifications = Loader.NotificationController
	if notifications then
		notifications:Show(reason, "error")
	end
end

-- Buys one `crateId` crate (its first pack) from anywhere, e.g. the garage's OPEN CRATE button.
function LobbyShopController:BuyCrate(crateId: string)
	local crate = CrateConfig.Crates[crateId]
	if not crate or not crate.enabled or not crate.packs[1] then
		return
	end
	local pack = crate.packs[1]
	if pack.medals then
		buyMedalPack(crate, pack)
	else
		PromptProduct:Fire({ kind = "crate", crateId = crate.id, count = pack.count })
	end
end

local function mapHeaders(list: ScrollingFrame)
	for tab, names in TAB_HEADERS do
		for _, name in names do
			local header = list:FindFirstChild(name)
			local first = tabHeaders[tab]
			if header and header:IsA("GuiObject") and (not first or header.LayoutOrder < first.LayoutOrder) then
				tabHeaders[tab] = header
			end
		end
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

-- Every tab's word is capped at this share of its tab's height, the size the longest (EXPLOSIONS) fits at, so the tabs
-- read alike at any screen size.
local TAB_TEXT_FILL = 0.38

local function fitTabText(tab: GuiObject)
	local label = tab:FindFirstChild("button_text")
	local limit = label and label:FindFirstChildOfClass("UITextSizeConstraint")
	if not limit then
		return
	end
	local function fit()
		limit.MaxTextSize = math.max(1, math.floor(tab.AbsoluteSize.Y * TAB_TEXT_FILL))
	end
	janitor:Add(tab:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit), "Disconnect")
	fit()
end

-- The add button jumps to the medal bundles.
local function bindMedalAdd(counter: Instance?)
	local add = counter and counter:FindFirstChild("add_button")
	if add and add:IsA("GuiButton") then
		janitor:Add(add.Activated:Connect(function()
			LobbyShopController:ShowMedals()
		end), "Disconnect")
	end
end

local function bindMedals(data: Instance)
	local counter = root and root:FindFirstChild("medal_counter", true)
	bindMedalAdd(counter)
	local background = counter and counter:FindFirstChild("number_background")
	local label = background and background:FindFirstChild("number_text")
	local medals = data:WaitForChild("Medals", 10)
	if medals and medals:IsA("NumberValue") then
		medalBalance = medals
	end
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
		log:WarnOnce(ROOT_NAME, "%s/%s is missing Background/shop_scrolling", GUI_NAME, ROOT_NAME)
		return false
	end
	frame.Visible = false
	root = frame
	scroll = list
	state = {
		scroll = list,
		premium = {},
		ownedExplosions = {},
		daily = nil,
		dailyAt = os.clock(),
		cards = cardJanitor,
		janitor = janitor,
		items = {},
		buyMedalPack = buyMedalPack,
	}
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
	mapHeaders(list)
	janitor:Add(list:GetPropertyChangedSignal("CanvasPosition"):Connect(followScroll), "Disconnect")
	fitArt(background)
	fitSlices(list)
	ShopMotion.Cards(list)
	for tabName in TAB_HEADERS do
		local tab = child(child(frame, "Buttons"), tabName)
		if tab and tab:IsA("GuiButton") then
			tabButtons[tabName] = tab
			tabColors[tabName] = if tab:IsA("ImageButton") then tab.ImageColor3 else Color3.new(1, 1, 1)
			fitTabText(tab)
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

local function onDaily(shop: ShopKit.State, data: any)
	if type(data) ~= "table" or type(data.day) ~= "number" then
		return
	end
	local before = if shop.daily then shop.daily.claimed else nil
	local status: ShopKit.Daily = {
		day = data.day,
		claimed = tonumber(data.claimed) or 0,
		canClaim = data.canClaim == true,
		secondsLeft = tonumber(data.secondsLeft) or 0,
	}
	shop.daily = status
	shop.dailyAt = os.clock()
	render()
	local card = if before and status.claimed > before then ShopDaily.Card(shop.scroll, status.claimed) else nil
	if card and root and root.Visible then
		UiMotion.Pop(card, CLAIM_POP)
		Sfx.Play("UI_Pop")
	end
end

function LobbyShopController:Init() end

function LobbyShopController:Start()
	if not bind() then
		return
	end
	local shop = state :: ShopKit.State
	janitor:Add(cardJanitor, "Destroy")
	janitor:Add(ShopSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and type(data.premium) == "table" then
			shop.premium = data.premium
			render()
		end
	end), "Disconnect")
	janitor:Add(CosmeticsSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.explosions) ~= "table" then
			return
		end
		table.clear(shop.ownedExplosions)
		for _, row in data.explosions do
			if type(row) == "table" and type(row.id) == "string" then
				shop.ownedExplosions[row.id] = row.owned == true
			end
		end
		render()
	end), "Disconnect")
	janitor:Add(ArsenalSnapshot.OnClientEvent:Connect(function(data: any)
		ArenaArsenal.Apply(data)
		render()
	end), "Disconnect")
	janitor:Add(DailyRewardUpdate.OnClientEvent:Connect(function(data: any)
		onDaily(shop, data)
	end), "Disconnect")
	-- RewardRevealController already shows the reason; the shop only adds the way to more medals.
	janitor:Add(CrateResult.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or data.ok == true or not NO_MEDALS[tostring(data.reason)] then
			return
		end
		if os.clock() - medalRequestAt > MEDAL_REPLY_SECONDS or LobbyPanels.Current() ~= PANEL_NAME then
			return
		end
		medalRequestAt = -math.huge
		LobbyShopController:ShowMedals()
	end), "Disconnect")
	janitor:Add(BuyWithMedalsResult.OnClientEvent:Connect(onMedalBuy), "Disconnect")
	janitor:Add(Loader.DupePickController.Changed:Connect(render) :: any, "Disconnect")
	ShopText.OnPricesChanged(render)
	ClientReady.BindPlayerData(bindMedals)

	local running = true
	janitor:Add(function()
		running = false
	end, true)
	task.spawn(function()
		while running do
			task.wait(1)
			local status = shop.daily
			if root and root.Visible and status and not status.canClaim then
				ShopDaily.Paint(shop)
			end
		end
	end)
	task.spawn(function()
		while running do
			task.wait(ROTATE_SECONDS)
			if root and root.Visible then
				ShopCrates.Rotate(shop)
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
