--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local CrateConfig = require(ReplicatedStorage.Shared.Config.CrateConfig)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local CardKit = require(script.Parent:WaitForChild("CardKit"))
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local InventoryUpdate = Packet("InventoryUpdate")
local RequestInventory = Packet("RequestInventory")
local OpenCrate = Packet("OpenCrate")

local PANEL_NAME = "Inventory"
local GUI_NAME = "LobbyInventory"
local ROOT_NAME = "Inventory"
local PICK_CARD_ID = "PickCard"
local LOADING = "LOADING..."
local EMPTY = "NOTHING HERE YET - CLAIM DAILY AND PLAYTIME REWARDS!"

local InventoryController = {}

local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local root: GuiObject? = nil
local summaryText: TextLabel? = nil
local emptyText: TextLabel? = nil
local scroll: ScrollingFrame? = nil
local template: GuiObject? = nil
local inventory: { [string]: any }? = nil
local inventoryAt = os.clock()

local function boostLeft(): number
	local left = if inventory then tonumber(inventory.coinBoostLeft) or 0 else 0
	return math.max(0, left - (os.clock() - inventoryAt))
end

local function paintSummary()
	local label = summaryText
	if not label then
		return
	end
	local keys = if inventory then tonumber(inventory.keys) or 0 else 0
	local text = `KEYS: {Format.Comma(keys)}`
	local left = boostLeft()
	if left > 0 then
		text ..= `   ·   {RewardsConfig.CoinBoost.Multiplier}x MEDALS: {Format.Clock(left)}`
	end
	label.Text = text
end

local function openItem(itemId: string)
	local reveal = Loader.RewardRevealController
	if itemId == PICK_CARD_ID and reveal then
		reveal:PickCard()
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

local function render()
	cardJanitor:Cleanup()
	paintSummary()
	local grid, card = scroll, template
	if not grid or not card then
		return
	end
	local items = if inventory and type(inventory.items) == "table" then inventory.items else {}
	local ids = ownedItemIds(items)
	for index, itemId in ids do
		local item = CrateConfig.Items[itemId]
		local openable = item.opener ~= nil and (item.opener ~= "Drops" or item.drops ~= nil)
		local keys = if item.keyCost and item.keyCost > 0 then ` · {item.keyCost} KEY(S)` else ""
		local clone = CardKit.Clone(card, grid, index, cardJanitor)
		CardKit.SetText(clone, "name_text", item.name)
		CardKit.SetText(clone, "count_text", `x{items[itemId]}`)
		CardKit.SetText(clone, "detail_text", if openable then `{item.blurb or "Ready to open"}{keys}` else "Contents coming soon")
		local image = card:GetAttribute(`Icon_{itemId}`) or card:GetAttribute("DefaultIcon")
		if type(image) == "string" then
			CardKit.SetImage(clone, "icon", image)
		end
		CardKit.SetButton(clone, if openable then "OPEN" else "SOON", openable, function()
			openItem(itemId)
		end, cardJanitor)
	end
	local empty = emptyText
	if empty then
		empty.Text = if inventory then EMPTY else LOADING
		empty.Visible = #ids == 0
	end
end

local function open()
	if not root then
		return
	end
	root.Visible = true
	RequestInventory:Fire({})
	render()
	local grid = scroll
	if grid then
		UiMotion.Stagger(CardKit.Cards(grid))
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
	local grid = background and background:FindFirstChild("items_scroll")
	local card = grid and grid:FindFirstChild("item_card")
	if not frame or not frame:IsA("GuiObject") or not background then
		warn(`[InventoryController] {GUI_NAME}/{ROOT_NAME}/background is missing`)
		return false
	end
	if not grid or not grid:IsA("ScrollingFrame") or not card or not card:IsA("GuiObject") then
		warn(`[InventoryController] {GUI_NAME} is missing items_scroll/item_card`)
		return false
	end
	frame.Visible = false
	card.Visible = false
	root, scroll, template = frame, grid, card
	summaryText = CardKit.Text(background, "summary_text")
	emptyText = CardKit.Text(background, "empty_text")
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
