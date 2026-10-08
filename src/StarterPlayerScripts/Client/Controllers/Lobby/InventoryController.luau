--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local CrateConfig = require(ReplicatedStorage.Shared.Config.CrateConfig)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local InventoryUpdate = Packet("InventoryUpdate")
local RequestInventory = Packet("RequestInventory")
local OpenCrate = Packet("OpenCrate")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local EquipLoadout = Packet("EquipLoadout")

local PANEL_NAME = "Inventory"
local GUI_NAME = "LobbyInventory"
local ROOT_NAME = "Inventory"
local PICK_CARD_ID = "PickCard"
local DIM = 0.45
local LOADING = "LOADING..."
local EMPTY_ITEMS ="NOTHING HERE YET - CLAIM DAILY AND PLAYTIME REWARDS!"
local EMPTY_COSMETICS = "NO SKINS OR EFFECTS YET - OPEN CRATES TO WIN SOME!"
local FALLBACK_SWATCH = Color3.fromRGB(165, 174, 194)

type Tab = "items" | "cosmetics"
type TabUi = { button: GuiButton, outline: UIStroke?, scroll: ScrollingFrame, template: GuiObject }

local InventoryController = {}

local janitor = Janitor.new()
local rowJanitor = Janitor.new()
local root: GuiObject? = nil
local summaryText: TextLabel? = nil
local emptyText: TextLabel? = nil
local tabs: { [Tab]: TabUi } = {}
local currentTab: Tab = "items"
local inventory: { [string]: any }? = nil
local inventoryAt = os.clock()
local cosmetics: { [string]: any }? = nil

local function textOf(parent: Instance, name: string): TextLabel?
	local found = parent:FindFirstChild(name, true)
	return if found and found:IsA("TextLabel") then found else nil
end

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

local function setButton(row: GuiObject, text: string, active: boolean, onClick: () -> ())
	local button = row:FindFirstChild("action_button")
	if not button or not button:IsA("GuiButton") then
		return
	end
	local label = textOf(button, "button_text")
	if label then
		label.Text = text
	end
	button.Active = active
	button.AutoButtonColor = active
	if button:IsA("ImageButton") then
		button.ImageTransparency = if active then 0 else DIM
	end
	rowJanitor:Add(button.Activated:Connect(function()
		if active then
			onClick()
		end
	end), "Disconnect")
end

local function addRow(tab: TabUi, order: number, name: string, detail: string): GuiObject
	local row = tab.template:Clone()
	row.Name = "row"
	row.LayoutOrder = order
	row.Visible = true
	local nameLabel, detailLabel = textOf(row, "name_text"), textOf(row, "detail_text")
	if nameLabel then
		nameLabel.Text = name
	end
	if detailLabel then
		detailLabel.Text = detail
	end
	row.Parent = tab.scroll
	rowJanitor:Add(row, "Destroy")
	return row
end

local function openItem(itemId: string)
	local reveal = Loader.RewardRevealController
	if itemId == PICK_CARD_ID and reveal then
		reveal:PickCard()
		return
	end
	OpenCrate:Fire({ crateId = itemId, count = 1 })
end

local function renderItems(tab: TabUi): number
	local items = if inventory and type(inventory.items) == "table" then inventory.items else {}
	local ids = {}
	for itemId, count in items do
		if CrateConfig.Items[itemId] and type(count) == "number" and count > 0 then
			table.insert(ids, itemId)
		end
	end
	table.sort(ids, function(a, b)
		return CrateConfig.Items[a].order < CrateConfig.Items[b].order
	end)
	for index, itemId in ids do
		local item = CrateConfig.Items[itemId]
		local openable = item.opener ~= nil and (item.opener ~= "Drops" or item.drops ~= nil)
		local keys = if item.keyCost and item.keyCost > 0 then ` · {item.keyCost} KEY(S)` else ""
		local detail = if openable then `{item.blurb or "Ready to open"}{keys}` else "Contents coming soon"
		local row = addRow(tab, index, `{item.name}  x{items[itemId]}`, detail)
		local icon = row:FindFirstChild("icon")
		local image = tab.template:GetAttribute(`Icon_{itemId}`) or tab.template:GetAttribute("DefaultIcon")
		if icon and icon:IsA("ImageLabel") and type(image) == "string" then
			icon.Image = image
		end
		setButton(row, if openable then "OPEN" else "SOON", openable, function()
			openItem(itemId)
		end)
	end
	return #ids
end

local function renderCosmeticKind(tab: TabUi, list: any, kind: "Skin" | "Explosion", startOrder: number): number
	local order = startOrder
	if type(list) ~= "table" then
		return order
	end
	for _, entry in list do
		if type(entry) ~= "table" or entry.owned ~= true or type(entry.id) ~= "string" then
			continue
		end
		local skin = if kind == "Skin" then SkinConfig.Get(entry.id) else nil
		local blast = if kind == "Explosion" then ExplosionConfig.Get(entry.id) else nil
		local config: any = skin or blast
		if not config then
			continue
		end
		order += 1
		local tierColor = SkinConfig.TierColors[config.tier :: SkinConfig.Tier] or FALLBACK_SWATCH
		local row = addRow(tab, order, config.name, `{string.upper(kind)} · {string.upper(config.tier)}`)
		local detail = textOf(row, "detail_text")
		if detail then
			detail.TextColor3 = tierColor
		end
		local swatch = row:FindFirstChild("swatch")
		if swatch and swatch:IsA("GuiObject") then
			local palette = if blast then blast.palette else nil
			swatch.BackgroundColor3 = if skin
				then skin.scheme.hull
				elseif palette then palette.fireball
				else blast and blast.glyphColors[1] or tierColor
		end
		local equipped = entry.equipped == true
		setButton(row, if equipped then "EQUIPPED" else "EQUIP", not equipped, function()
			EquipLoadout:Fire({ kind = kind, id = entry.id })
		end)
	end
	return order
end

local function render()
	rowJanitor:Cleanup()
	paintSummary()
	local count = 0
	for name, tab in tabs do
		local shown = name == currentTab
		tab.scroll.Visible = shown
		if tab.outline then
			tab.outline.Enabled = shown
		end
		if not shown then
			continue
		end
		if name == "items" then
			count = renderItems(tab)
		else
			local data = cosmetics or {}
			count = renderCosmeticKind(tab, data.explosions, "Explosion", renderCosmeticKind(tab, data.skins, "Skin", 0))
		end
	end
	local empty = emptyText
	if empty then
		local loaded = if currentTab == "items" then inventory ~= nil else cosmetics ~= nil
		empty.Text = if not loaded then LOADING elseif currentTab == "items" then EMPTY_ITEMS else EMPTY_COSMETICS
		empty.Visible = count == 0
	end
end

local function selectTab(name: Tab)
	currentTab = name
	render()
	local tab = tabs[name]
	if tab then
		local rows = {}
		for _, child in tab.scroll:GetChildren() do
			if child.Name == "row" and child:IsA("GuiObject") then
				table.insert(rows, child)
			end
		end
		table.sort(rows, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		UiMotion.Stagger(rows)
	end
end

local function open()
	if not root then
		return
	end
	root.Visible = true
	RequestInventory:Fire({})
	RequestCosmetics:Fire({})
	selectTab("items")
end

local function close()
	if root then
		root.Visible = false
	end
end

local function bindTab(background: Instance, name: Tab, buttonName: string, scrollName: string, templateName: string)
	local button = background:FindFirstChild(buttonName, true)
	local scroll = background:FindFirstChild(scrollName)
	local template = scroll and scroll:FindFirstChild(templateName)
	if not button or not button:IsA("GuiButton") or not scroll or not scroll:IsA("ScrollingFrame") then
		warn(`[InventoryController] {GUI_NAME} is missing {buttonName} or {scrollName}`)
		return
	end
	if not template or not template:IsA("GuiObject") then
		warn(`[InventoryController] {GUI_NAME} is missing {scrollName}/{templateName}`)
		return
	end
	template.Visible = false
	local outline = button:FindFirstChild("ActiveOutline")
	tabs[name] = {
		button = button,
		outline = if outline and outline:IsA("UIStroke") then outline else nil,
		scroll = scroll,
		template = template,
	}
	janitor:Add(button.Activated:Connect(function()
		if currentTab ~= name then
			selectTab(name)
		end
	end), "Disconnect")
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	if not frame or not frame:IsA("GuiObject") or not background then
		warn(`[InventoryController] {GUI_NAME}/{ROOT_NAME}/background is missing`)
		return false
	end
	frame.Visible = false
	root = frame
	summaryText = textOf(background, "summary_text")
	emptyText = textOf(background, "empty_text")
	bindTab(background, "items", "tab_items", "items_scroll", "item_row")
	bindTab(background, "cosmetics", "tab_cosmetics", "cosmetics_scroll", "cosmetic_row")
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
	janitor:Add(rowJanitor, "Destroy")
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
	janitor:Add(CosmeticsSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		cosmetics = data
		if root and root.Visible and currentTab == "cosmetics" then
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
