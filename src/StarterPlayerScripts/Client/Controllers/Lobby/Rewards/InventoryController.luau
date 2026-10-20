--!strict
local RunService = game:GetService("RunService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local RandomOdds = require("@game/ReplicatedStorage/Shared/Util/Data/RandomOdds")
local CardKit = require("../CardKit")
local LobbyPanels = require("../LobbyPanels")
local UiMotion = require("../../Core/Ui/UiMotion")

local InventoryUpdate = Packet("InventoryUpdate")
local RequestInventory = Packet("RequestInventory")
local OpenCrate = Packet("OpenCrate")
local FunnelStep = Packet("FunnelStep")

local PANEL_NAME = "Inventory"
local GUI_NAME = "LobbyInventory"
local ROOT_NAME = "Inventory"
local LOADING = "LOADING..."
local CHIP_MIN_TEXT = 9
local EMPTY_ITEMS = "NOTHING HERE YET - CLAIM DAILY AND PLAYTIME REWARDS!"
local SOON_TEXT = "COMING SOON"
local SOON_BLURB = "Contents coming soon"
-- The details button names what the item's opener does.
local VERBS: { [string]: string } = { Drops = "OPEN", PickCard = "PICK", CoinGacha = "SPIN", SkinTicket = "USE" }
local UNSELECTED_DIM = 0.3
local ACTION_HOVER = 1.1
local CARD_HOVER = 1.08
local SWIRL_SPEED = 12
local SELECTED_SWIRL_SPEED = 40
local ICON_BOB = 0.025
local SELECTED_ICON_PULSE = 0.07

local InventoryController = {}

local log = Log.new("InventoryController")

local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local detailJanitor = Janitor.new()
local root: GuiObject? = nil
local scroll: ScrollingFrame? = nil
local template: GuiObject? = nil
local keysText: TextLabel? = nil
local boostChip: GuiObject? = nil
local boostText: TextLabel? = nil
local emptyText: TextLabel? = nil
local details: GuiObject? = nil
local cards: { [string]: GuiObject } = {}
local cardColors: { [string]: Color3 } = {}
local selectedId: string? = nil
local breathing: Tween? = nil
local inventory: { [string]: any }? = nil
local inventoryAt = os.clock()
local shownKey: string? = nil

local function boostLeft(key: string): number
	local left = if inventory then tonumber(inventory[key]) or 0 else 0
	return math.max(0, left - (os.clock() - inventoryAt))
end

local function paintSummary()
	if keysText then
		local keys = if inventory then tonumber(inventory.keys) or 0 else 0
		keysText.Text = if keys == 1 then "1 KEY" else `{Format.Comma(keys)} KEYS`
	end
	local medalsLeft, xpLeft = boostLeft("coinBoostLeft"), boostLeft("xpBoostLeft")
	if boostChip then
		boostChip.Visible = medalsLeft > 0 or xpLeft > 0
	end
	if boostText then
		local parts = {}
		if medalsLeft > 0 then
			table.insert(parts, `{RewardsConfig.CoinBoost.Multiplier}X MEDALS {Format.Clock(medalsLeft)}`)
		end
		if xpLeft > 0 then
			table.insert(parts, `{RewardsConfig.XpBoost.Multiplier}X XP {Format.Clock(xpLeft)}`)
		end
		boostText.Text = table.concat(parts, "  ")
	end
end

local function openItem(itemId: string)
	local reveal = Loader.RewardRevealController
	if reveal and not reveal:TryOpen() then
		return
	end
	local item = CrateConfig.Items[itemId]
	if item and item.opener == "PickCard" and reveal then
		reveal:PickCard(itemId)
		return
	end
	OpenCrate:Fire({ crateId = itemId, count = 1 })
end

local function ownedItemIds(items: { [string]: any }): { string }
	local ids = {}
	for itemId, count in items do
		if CrateConfig.Items[itemId] and type(count) == "number" and count > 0 then
			table.insert(ids, itemId)
		end
	end
	table.sort(ids, function(a, b)
		return CrateConfig.Items[a].order < CrateConfig.Items[b].order
	end)
	return ids
end

local function isOpenable(item: CrateConfig.Item): boolean
	return item.opener ~= nil and (item.opener ~= "Drops" or item.drops ~= nil)
end

local function paintDetails()
	detailJanitor:Cleanup()
	local panel = details
	if not panel then
		return
	end
	local itemId = selectedId
	local item = itemId and CrateConfig.Items[itemId]
	panel.Visible = item ~= nil
	if not itemId or not item then
		return
	end
	local items = if inventory and type(inventory.items) == "table" then inventory.items else {}
	local openable = isOpenable(item)
	CardKit.SetText(panel, "detail_name", string.upper(item.name))
	CardKit.SetText(panel, "detail_count", `x{items[itemId] or 0}`)
	local keys = if item.keyCost and item.keyCost > 0 then ` · {item.keyCost} KEY(S)` else ""
	CardKit.SetText(panel, "detail_blurb", if openable then `{item.blurb or ""}{keys}` else SOON_BLURB)
	local own = ImagesConfig.Reward(itemId)
	local image = if own ~= "" then own
		else template and (template:GetAttribute(`Icon_{itemId}`) or template:GetAttribute("DefaultIcon"))
	if type(image) == "string" then
		CardKit.SetImage(panel, "detail_icon", image)
	end
	local verb = if openable then VERBS[item.opener or ""] or "OPEN" else SOON_TEXT
	CardKit.SetButton(panel, verb, openable, function()
		openItem(itemId)
	end, detailJanitor)
	-- Anything held that rolls at random shows its odds (it may have come from a Robux pack).
	local odds = panel:FindFirstChild("odds_button")
	if odds and odds:IsA("GuiButton") then
		local _, rows = RandomOdds.Item(itemId)
		odds.Visible = openable and #rows > 1
		detailJanitor:Add(odds.Activated:Connect(function()
			local panelController = Loader.OddsPanelController
			if panelController then
				panelController:ShowItem(itemId)
			end
		end), "Disconnect")
	end
	local label = panel:FindFirstChild("button_text", true)
	if label and label:IsA("GuiObject") then
		if openable and not breathing then
			breathing = UiMotion.Breathe(label)
		elseif not openable and breathing then
			breathing:Cancel()
			breathing = nil
			local scale = label:FindFirstChildOfClass("UIScale")
			if scale then
				scale.Scale = 1
			end
		end
	end
end

local function paintSelection()
	for itemId, card in cards do
		local selected = itemId == selectedId
		local color = cardColors[itemId]
		if color and (card:IsA("ImageLabel") or card:IsA("ImageButton")) then
			(card :: any).ImageColor3 = if selected then color else color:Lerp(Color3.new(0, 0, 0), UNSELECTED_DIM)
		end
	end
	paintDetails()
end

local function selectItem(itemId: string)
	local changed = selectedId ~= itemId
	selectedId = itemId
	paintSelection()
	local panel = details
	local icon = panel and panel:FindFirstChild("detail_icon")
	if changed and icon and icon:IsA("GuiObject") then
		UiMotion.Pop(icon, 1.25)
		Sfx.Play("UI_Pop", 0.4, 1.2)
	end
end

-- Keeps the cards alive while the panel is open: each swirl turns, each icon bobs, the selected icon breathes.
local function animateCards(dt: number)
	local panel = root
	if not panel or not panel.Visible then
		return
	end
	local t = os.clock()
	local index = 0
	for itemId, card in cards do
		index += 1
		local selected = itemId == selectedId
		local swirl = card:FindFirstChild("swirl")
		if swirl and swirl:IsA("GuiObject") then
			swirl.Rotation = (swirl.Rotation + dt * (if selected then SELECTED_SWIRL_SPEED else SWIRL_SPEED)) % 360
		end
		local icon = card:FindFirstChild("icon")
		local home = template and template:FindFirstChild("icon")
		if icon and icon:IsA("GuiObject") and home and home:IsA("GuiObject") then
			local phase = t * 2 + card.LayoutOrder * 0.8
			icon.Position = home.Position + UDim2.fromScale(0, math.sin(phase) * ICON_BOB)
			local grow = if selected then 1 + math.sin(t * 4) * SELECTED_ICON_PULSE + SELECTED_ICON_PULSE else 1
			icon.Size = UDim2.new(home.Size.X.Scale * grow, 0, home.Size.Y.Scale * grow, 0)
		end
	end
end

local function fillItems(): number
	local scroller, card = scroll, template
	local items = if inventory and type(inventory.items) == "table" then inventory.items else {}
	local ids = ownedItemIds(items)
	if not table.find(ids, selectedId :: any) then
		selectedId = ids[1]
	end
	if not scroller or not card then
		return #ids
	end
	local parts = { if inventory then "loaded" else "loading" }
	for _, itemId in ids do
		table.insert(parts, `{itemId}={items[itemId]}`)
	end
	local key = table.concat(parts, ",")
	if key == shownKey then
		paintSelection()
		return #ids
	end
	shownKey = key
	cardJanitor:Cleanup()
	table.clear(cards)
	for index, itemId in ids do
		local item = CrateConfig.Items[itemId]
		local clone = CardKit.Clone(card, scroller, index, cardJanitor)
		CardKit.SetText(clone, "name_text", item.name)
		CardKit.SetText(clone, "count_text", `x{items[itemId]}`)
		local own = ImagesConfig.Reward(itemId)
		local image = if own ~= "" then own else card:GetAttribute(`Icon_{itemId}`) or card:GetAttribute("DefaultIcon")
		if type(image) == "string" then
			CardKit.SetImage(clone, "icon", image)
		end
		local color = card:GetAttribute(`Color_{itemId}`) or card:GetAttribute("DefaultColor")
		cardColors[itemId] = if typeof(color) == "Color3" then color else Color3.new(1, 1, 1)
		if clone:IsA("GuiButton") then
			UiMotion.Button(clone)
			cardJanitor:Add(clone.Activated:Connect(function()
				selectItem(itemId)
			end), "Disconnect")
		end
		cards[itemId] = clone
	end
	paintSelection()
	return #ids
end

-- Cards are only rebuilt when what they show changes: the reply to the request made on open usually matches
-- what is already shown, and rebuilding anyway would flicker the cards and cut their stagger short.
local function render()
	paintSummary()
	local count = fillItems()
	local empty = emptyText
	if empty then
		empty.Text = if inventory then EMPTY_ITEMS else LOADING
		empty.Visible = count == 0
	end
end

local function open()
	if not root then
		return
	end
	root.Visible = true
	RequestInventory:Fire({})
	FunnelStep:Fire({ funnel = "Crate", step = "CratesShown" })
	render()
	if scroll then
		UiMotion.Stagger(CardKit.Cards(scroll))
	end
end

local function close()
	if root then
		root.Visible = false
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	local scroller = background and background:FindFirstChild("items_scroll")
	local card = scroller and scroller:FindFirstChild("item_card")
	if not frame or not frame:IsA("GuiObject") or not background then
		log:WarnOnce(ROOT_NAME, "%s/%s/background is missing; the inventory panel is not bound", GUI_NAME, ROOT_NAME)
		return false
	end
	if not scroller or not scroller:IsA("ScrollingFrame") or not card or not card:IsA("GuiObject") then
		log:WarnOnce(
			"item_card",
			"%s/%s/background/items_scroll/item_card is missing; the inventory panel is not bound",
			GUI_NAME,
			ROOT_NAME
		)
		return false
	end
	frame.Visible = false
	card.Visible = false
	-- Set before the panel's first open binds its buttons; an attribute authored in Studio wins.
	if card:GetAttribute("HoverScale") == nil then
		card:SetAttribute("HoverScale", CARD_HOVER)
	end
	local action = background:FindFirstChild("action_button", true)
	if action and action:GetAttribute("HoverScale") == nil then
		action:SetAttribute("HoverScale", ACTION_HOVER)
	end
	root = frame
	scroll = scroller
	template = card
	local chips = background:FindFirstChild("chips")
	local keys = chips and chips:FindFirstChild("keys_chip")
	local boost = chips and chips:FindFirstChild("boost_chip")
	keysText = if keys then CardKit.Text(keys, "text") else nil
	boostChip = if boost and boost:IsA("GuiObject") then boost else nil
	boostText = if boost then CardKit.Text(boost, "text") else nil
	-- The chips grow sideways to fit their text, so it cannot be TextScaled; it follows the chip's height instead.
	for _, label in { keysText, boostText } :: { TextLabel? } do
		if label then
			local function fit()
				label.TextSize = math.max(CHIP_MIN_TEXT, math.floor(label.AbsoluteSize.Y))
			end
			janitor:Add(label:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit), "Disconnect")
			fit()
		end
	end
	emptyText = CardKit.Text(background, "empty_text")
	local detailsFrame = background:FindFirstChild("details")
	details = if detailsFrame and detailsFrame:IsA("GuiObject") then detailsFrame else nil
	local closeButton = background:FindFirstChild("close")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	return true
end

function InventoryController:Init() end

function InventoryController:Start()
	if not bind() then
		return
	end
	janitor:Add(cardJanitor, "Destroy")
	janitor:Add(detailJanitor, "Destroy")
	janitor:Add(RunService.RenderStepped:Connect(animateCards), "Disconnect")
	janitor:Add(InventoryUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		inventory = data
		inventoryAt = os.clock()
		if root and root.Visible then
			render()
		end
	end), "Disconnect")
	local running = true
	janitor:Add(function()
		running = false
	end, true)
	task.spawn(function()
		while running do
			task.wait(1)
			if root and root.Visible then
				paintSummary()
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

return InventoryController
