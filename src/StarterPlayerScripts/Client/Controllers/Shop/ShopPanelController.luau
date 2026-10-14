--!strict

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local Wallet = require("@game/ReplicatedStorage/Shared/Util/Data/Wallet")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ShopPremiumView = require("./Views/ShopPremiumView")
local ShopInventoryView = require("./Views/ShopInventoryView")
local DailyRewardStrip = require("./Views/DailyRewardStrip")
local ShopText = require("./Views/ShopText")

local ShopSnapshot = Packet("ShopSnapshot")
local RequestShop = Packet("RequestShop")
local BuyShopItem = Packet("BuyShopItem")
local ShopResult = Packet("ShopResult")
local EquipCosmetic = Packet("EquipCosmetic")
local InventoryUpdate = Packet("InventoryUpdate")
local RequestInventory = Packet("RequestInventory")
local OpenCrate = Packet("OpenCrate")
local DailyRewardUpdate = Packet("DailyRewardUpdate")
local ClaimDailyReward = Packet("ClaimDailyReward")
local RequestDailyRewardData = Packet("RequestDailyRewardData")

local Colors = UiTheme.Colors

local PANEL_SIZE = Vector2.new(780, 540)
local TAB_HEIGHT = 40
local GAP = 8
local PREMIUM_TABS = {
	{ id = "Crates", label = "Crates" },
	{ id = "Skins", label = "Skins" },
	{ id = "Medals", label = "Medals" },
	{ id = "Inventory", label = "Inventory" },
}

local ShopPanelController = {}

local janitor = Janitor.new()
local list: ScrollingFrame? = nil
local tabs: UiTheme.Tabs? = nil
local daily: DailyRewardStrip.Strip? = nil
local shopData: { [string]: any }? = nil
local inventory: { [string]: any }? = nil
local inventoryAt = os.clock()
local selectedCategory = "Crates"
local dailyWaiting = false

local function sortedCategories(data: { [string]: any }): { { [string]: any } }
	local categories = {}
	if type(data.categories) == "table" then
		for _, category in data.categories do
			if type(category) == "table" and type(category.id) == "string" and type(category.entries) == "table" then
				table.insert(categories, category)
			end
		end
	end
	table.sort(categories, function(a, b)
		return (a.order or 0) < (b.order or 0)
	end)
	return categories
end

local function entryOptions(entry: { [string]: any }, index: number, balance: number): UiTheme.RowOptions
	local entryId = entry.id
	local slot = entry.slot
	local price = if type(entry.price) == "number" then entry.price else 0
	local options: UiTheme.RowOptions = {
		title = tostring(entry.name or entryId),
		detail = `{Format.Comma(price)} medals`,
		layoutOrder = index,
		accent = Colors.Neutral,
	}
	local cosmetic = entry.kind == "Cosmetic" and type(slot) == "string"
	if entry.owned then
		options.accent = Colors.Good
		options.detail = "Owned"
		if not cosmetic then
			options.badge = "Owned"
		elseif entry.equipped then
			options.action = {
				text = "Unequip",
				color = Colors.Neutral,
				onClick = function()
					EquipCosmetic:Fire({ slot = slot, cosmeticId = "" })
				end,
			}
		else
			options.action = {
				text = "Equip",
				color = Colors.Blue,
				onClick = function()
					EquipCosmetic:Fire({ slot = slot, cosmeticId = entryId })
				end,
			}
		end
	elseif entry.locked then
		options.detail = tostring(entry.requirement or "Locked")
		options.action = { text = "Locked", color = Colors.Neutral, enabled = false }
	else
		options.action = {
			text = `Buy {Format.Comma(price)}`,
			color = if balance >= price then Colors.Accent else Colors.Neutral,
			onClick = function()
				BuyShopItem:Fire({ entryId = entryId })
			end,
		}
	end
	return options
end

local function boostLeft(): number
	local left = if inventory then tonumber(inventory.coinBoostLeft) or 0 else 0
	return math.max(0, left - (os.clock() - inventoryAt))
end

local function openItem(itemId: string)
	local RewardReveal = Loader.RewardRevealController
	if RewardReveal and not RewardReveal:TryOpen() then
		return
	end
	local item = CrateConfig.Items[itemId]
	if item and item.opener == "PickCard" and RewardReveal then
		RewardReveal:PickCard(itemId)
		return
	end
	OpenCrate:Fire({ crateId = itemId, count = 1 })
end

local function renderEarned(scroller: ScrollingFrame, category: { [string]: any })
	local balance = Wallet.Get()
	for index, entry in category.entries do
		if type(entry) == "table" and type(entry.id) == "string" then
			UiTheme.Row(scroller, entryOptions(entry, index, balance))
		end
	end
end

local function render()
	local scroller = list
	if not scroller then
		return
	end
	local items = table.clone(PREMIUM_TABS)
	local earned: { [string]: any }? = nil
	local categories = if shopData then sortedCategories(shopData) else {}
	for _, category in categories do
		table.insert(items, { id = category.id, label = tostring(category.name or category.id) })
		if category.id == selectedCategory then
			earned = category
		end
	end
	if tabs then
		tabs.Set(items, selectedCategory)
	end

	UiTheme.ClearChildren(scroller)
	local premium = if shopData then shopData.premium else nil
	if selectedCategory == "Crates" then
		ShopPremiumView.Crates(scroller, premium)
	elseif selectedCategory == "Skins" then
		ShopPremiumView.Skins(scroller, premium)
	elseif selectedCategory == "Medals" then
		ShopPremiumView.Medals(scroller, if inventory then tonumber(inventory.medals) or 0 else 0)
	elseif selectedCategory == "Inventory" then
		ShopInventoryView.Render(scroller, inventory, boostLeft(), openItem)
	elseif earned then
		renderEarned(scroller, earned)
	end
end

local function buildTabs(body: Frame)
	local host: ScrollingFrame = UiTheme.New("ScrollingFrame", {
		Name = "TabStrip",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, TAB_HEIGHT),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Colors.Stroke,
	}, body)
	local strip = UiTheme.Tabs(host, function(id)
		selectedCategory = id
		render()
	end)
	strip.root.Size = UDim2.fromOffset(0, TAB_HEIGHT - 4)
	strip.root.AutomaticSize = Enum.AutomaticSize.X
	tabs = strip
end

local function build(body: Frame)
	buildTabs(body)
	local listHeight = TAB_HEIGHT + DailyRewardStrip.Height + GAP * 2
	list = UiTheme.List(body, 8, UDim2.fromOffset(0, TAB_HEIGHT + GAP), UDim2.new(1, 0, 1, -listHeight))
	daily = DailyRewardStrip.Build(body, function()
		ClaimDailyReward:Fire({})
	end)
	render()
end

local function tickTimers()
	local strip = daily
	if strip then
		strip.Tick()
		if dailyWaiting and strip.SecondsLeft() <= 0 then
			dailyWaiting = false
			RequestDailyRewardData:Fire({})
		end
	end
	if selectedCategory == "Inventory" and boostLeft() > 0 then
		render()
	end
end

local function pullAll()
	RequestShop:Fire({})
	RequestInventory:Fire({})
	RequestDailyRewardData:Fire({})
end

-- The authored shop (LobbyShopController) is the storefront; this panel holds crates, inventory and the earned shop.
function ShopPanelController:OpenTab(tab: string)
	selectedCategory = tab
	render()
	Loader.LobbyController:OpenPanel("Shop")
end

function ShopPanelController:Init() end

function ShopPanelController:Start()
	janitor:Add(ShopSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			shopData = data
			render()
		end
	end), "Disconnect")
	janitor:Add(InventoryUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			inventory = data
			inventoryAt = os.clock()
			render()
		end
	end), "Disconnect")
	janitor:Add(DailyRewardUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or not daily then
			return
		end
		dailyWaiting = data.canClaim ~= true
		daily.Update(data)
	end), "Disconnect")
	janitor:Add(ShopResult.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		-- The server already says "Unlocked ...!", "Not enough medals." and the locked reason itself.
		if data.ok ~= true and data.reason ~= "Locked" and data.reason ~= "CannotAfford" then
			Loader.NotificationController:Show(ShopText.Reason(data.reason), "error")
		end
	end), "Disconnect")
	Wallet.OnChanged(function()
		render()
	end)
	ShopText.OnPricesChanged(render)

	Loader.LobbyController:RegisterPanel({
		id = "Shop",
		title = "Crates & Inventory",
		icon = "🛒",
		order = 2,
		size = PANEL_SIZE,
		build = build,
		onOpen = pullAll,
	})
	pullAll()

	local running = true
	janitor:Add(function()
		running = false
	end, true)
	task.spawn(function()
		while running do
			task.wait(1)
			tickTimers()
		end
	end)
end

return ShopPanelController
