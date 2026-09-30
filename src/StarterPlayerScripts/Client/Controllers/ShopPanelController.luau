--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local Wallet = require(ReplicatedStorage.Shared.Util.Wallet)

local ShopSnapshot = Packet("ShopSnapshot")
local RequestShop = Packet("RequestShop")
local BuyShopItem = Packet("BuyShopItem")
local ShopResult = Packet("ShopResult")
local EquipCosmetic = Packet("EquipCosmetic")

local Colors = UiTheme.Colors

local ShopPanelController = {}

local janitor = Janitor.new()
local list: ScrollingFrame? = nil
local tabs: UiTheme.Tabs? = nil
local shopData: { [string]: any }? = nil
local selectedCategory: string? = nil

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
		detail = `{Format.Comma(price)} currency`,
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

local function render()
	local scroller, data = list, shopData
	if not scroller or not data then
		return
	end
	local categories = sortedCategories(data)
	local items = {}
	local current: { [string]: any }? = nil
	for _, category in categories do
		table.insert(items, { id = category.id, label = tostring(category.name or category.id) })
		if category.id == selectedCategory then
			current = category
		end
	end
	if not current and categories[1] then
		current = categories[1]
		selectedCategory = categories[1].id
	end
	if tabs then
		tabs.Set(items, selectedCategory)
	end

	UiTheme.ClearChildren(scroller)
	if not current then
		return
	end
	local balance = Wallet.Get()
	for index, entry in current.entries do
		if type(entry) == "table" and type(entry.id) == "string" then
			UiTheme.Row(scroller, entryOptions(entry, index, balance))
		end
	end
end

local function build(body: Frame)
	tabs = UiTheme.Tabs(body, function(id)
		selectedCategory = id
		render()
	end)
	list = UiTheme.List(body, 8, UDim2.fromOffset(0, 46), UDim2.new(1, 0, 1, -46))
	render()
end

function ShopPanelController:Init() end

function ShopPanelController:Start()
	janitor:Add(ShopSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			shopData = data
			render()
		end
	end))
	janitor:Add(ShopResult.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		if data.ok == true then
			Loader.NotificationController:Show("Purchase complete", "success")
		else
			Loader.NotificationController:Show(tostring(data.reason or "That didn't work"), "error")
		end
	end))
	Wallet.OnChanged(function()
		render()
	end)

	Loader.LobbyController:RegisterPanel({
		id = "Shop",
		title = "Shop",
		icon = "🛒",
		order = 2,
		build = build,
		onOpen = function()
			RequestShop:Fire({})
		end,
	})
	RequestShop:Fire({})
end

return ShopPanelController
