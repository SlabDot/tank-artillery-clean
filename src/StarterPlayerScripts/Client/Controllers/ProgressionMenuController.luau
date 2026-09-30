--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local WorldLabel = require(ReplicatedStorage.Shared.Util.WorldLabel)

local ClassSnapshot = Packet("ClassSnapshot")
local EquipClass = Packet("EquipClass")
local UnlockClass = Packet("UnlockClass")
local ShopSnapshot = Packet("ShopSnapshot")
local RequestShop = Packet("RequestShop")
local BuyShopItem = Packet("BuyShopItem")
local EquipCosmetic = Packet("EquipCosmetic")
local RankSnapshot = Packet("RankSnapshot")
local RequestProgressionData = Packet("RequestProgressionData")
local RoundState = Packet("RoundState")

local ROW_HEIGHT = 64
local BUTTON_COLOR = Color3.fromRGB(60, 130, 90)
local MUTED_COLOR = Color3.fromRGB(70, 70, 80)
local PANEL_MAX_SIZE = Vector2.new(460, 420)
local TEMPLATE_BUTTON = "Crafting"
local TABS = { "Classes", "Shop" }

local ProgressionMenuController = {}

local player = Players.LocalPlayer
local openTab: string? = nil
local classData: { [string]: any }? = nil
local shopData: { [string]: any }? = nil
local rankText = ""
local launchers: { GuiObject } = {}
local panel: Frame? = nil
local list: ScrollingFrame? = nil
local header: TextLabel? = nil

local function corner(parent: Instance)
	Instance.new("UICorner").Parent = parent
end

local function button(parent: Instance, text: string, color: Color3, onClick: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.BackgroundColor3 = color
	b.TextColor3 = WorldLabel.Face
	b.Font = WorldLabel.Font
	b.TextScaled = true
	b.Text = text
	b.AutoButtonColor = true
	b.Parent = parent
	corner(b)
	b.Activated:Connect(onClick)
	return b
end

local function label(parent: Instance, text: string, size: UDim2, position: UDim2, color: Color3?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = position
	l.Font = WorldLabel.Font
	l.TextColor3 = color or WorldLabel.Face
	l.TextScaled = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = text
	l.Parent = parent
	return l
end

local function clearRows()
	local scroller = list
	if not scroller then
		return
	end
	for _, child in scroller:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
end

local function addRow(order: number, title: string, detail: string, action: string?, actionColor: Color3, onAction: (() -> ())?)
	local scroller = list
	if not scroller then
		return
	end
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -8, 0, ROW_HEIGHT)
	row.BackgroundColor3 = WorldLabel.Ink
	row.BackgroundTransparency = 0.2
	row.LayoutOrder = order
	row.Parent = scroller
	corner(row)
	label(row, title, UDim2.new(0.62, -10, 0.5, -4), UDim2.fromOffset(10, 4))
	label(row, detail, UDim2.new(0.62, -10, 0.4, -4), UDim2.new(0, 10, 0.55, 0), Color3.fromRGB(190, 190, 200))
	if action then
		local b = button(row, action, actionColor, onAction or function() end)
		b.AnchorPoint = Vector2.new(1, 0.5)
		b.Position = UDim2.new(1, -10, 0.5, 0)
		b.Size = UDim2.new(0.34, 0, 0.62, 0)
		b.Active = onAction ~= nil
		b.AutoButtonColor = onAction ~= nil
	end
end

local function renderClasses()
	local data = classData
	if not data or type(data.classes) ~= "table" then
		return
	end
	for index, class in data.classes do
		if type(class) ~= "table" or type(class.id) ~= "string" then
			continue
		end
		local levelText = `Lv {class.level or 1}`
		if type(class.nextXp) == "number" then
			levelText ..= ` ({class.levelXp or 0}/{class.nextXp} xp)`
		end
		local detail = `{levelText} · {class.blurb or ""}`
		local classId = class.id
		if class.id == data.equipped then
			addRow(index, class.name, detail, "Equipped", MUTED_COLOR, nil)
		elseif class.owned then
			addRow(index, class.name, detail, "Equip", BUTTON_COLOR, function()
				EquipClass:Fire({ classId = classId })
			end)
		elseif class.locked then
			addRow(index, class.name, tostring(class.requirement or ""), "Locked", MUTED_COLOR, nil)
		else
			addRow(index, class.name, detail, `Buy {Format.Comma(class.price or 0)}`, BUTTON_COLOR, function()
				UnlockClass:Fire({ classId = classId })
			end)
		end
	end
end

local function renderShop()
	local data = shopData
	if not data or type(data.categories) ~= "table" then
		return
	end
	local order = 0
	for _, category in data.categories do
		if type(category) ~= "table" or category.id == "Classes" or type(category.entries) ~= "table" then
			continue
		end
		for _, entry in category.entries do
			if type(entry) ~= "table" or type(entry.id) ~= "string" then
				continue
			end
			order += 1
			local entryId = entry.id
			local slot = entry.slot
			local detail = `{category.name} · {slot or ""}`
			if entry.owned and entry.equipped then
				addRow(order, entry.name, detail, "Unequip", MUTED_COLOR, function()
					EquipCosmetic:Fire({ slot = slot, cosmeticId = "" })
				end)
			elseif entry.owned then
				addRow(order, entry.name, detail, "Equip", BUTTON_COLOR, function()
					EquipCosmetic:Fire({ slot = slot, cosmeticId = entryId })
				end)
			elseif entry.locked then
				addRow(order, entry.name, tostring(entry.requirement or ""), "Locked", MUTED_COLOR, nil)
			else
				addRow(order, entry.name, detail, `Buy {Format.Comma(entry.price or 0)}`, BUTTON_COLOR, function()
					BuyShopItem:Fire({ entryId = entryId })
				end)
			end
		end
	end
end

local function render()
	local frame = panel
	if not frame then
		return
	end
	frame.Visible = openTab ~= nil
	if not openTab then
		return
	end
	if header then
		header.Text = `{openTab}   {rankText}`
	end
	clearRows()
	if openTab == "Classes" then
		renderClasses()
	else
		renderShop()
	end
end

local function open(tab: string)
	openTab = if openTab == tab then nil else tab
	if openTab then
		RequestProgressionData:Fire({})
		RequestShop:Fire({})
	end
	render()
end

-- The authored left menu (Inventory, Settings, Crafting) is the style the game already uses, so the
-- launchers are clones of its Crafting button. A place without that menu gets plain buttons.
local function buildLaunchers(screen: ScreenGui)
	local main = player:WaitForChild("PlayerGui"):WaitForChild("Main", 10)
	local left = main and main:FindFirstChild("Left")
	local template = left and left:FindFirstChild(TEMPLATE_BUTTON)
	for index, tab in TABS do
		local launcher: GuiObject
		if left and template and template:IsA("GuiObject") then
			launcher = template:Clone()
			launcher.Name = tab
			launcher.LayoutOrder = template.LayoutOrder + index
			local title = launcher:FindFirstChild("Title")
			if title and title:IsA("TextLabel") then
				title.Text = tab
			end
			local hit = launcher:FindFirstChildWhichIsA("GuiButton")
			if hit then
				hit.Activated:Connect(function()
					open(tab)
				end)
			end
			launcher.Parent = left
		else
			launcher = button(screen, tab, WorldLabel.Ink, function()
				open(tab)
			end)
			launcher.AnchorPoint = Vector2.new(0, 0.5)
			launcher.Position = UDim2.new(0, 16, 0.5, (index - 1) * 56)
			launcher.Size = UDim2.fromOffset(130, 48)
		end
		table.insert(launchers, launcher)
	end
end

local function build()
	local screen = Instance.new("ScreenGui")
	screen.Name = "ProgressionMenu"
	screen.ResetOnSpawn = false

	buildLaunchers(screen)

	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromScale(0.9, 0.7)
	frame.BackgroundColor3 = WorldLabel.Ink
	frame.BackgroundTransparency = 0.1
	frame.Visible = false
	frame.Parent = screen
	corner(frame)
	local constraint = Instance.new("UISizeConstraint")
	constraint.MaxSize = PANEL_MAX_SIZE
	constraint.Parent = frame
	header = label(frame, "", UDim2.new(1, -70, 0, 36), UDim2.fromOffset(14, 8), WorldLabel.Accent)
	local close = button(frame, "X", MUTED_COLOR, function()
		openTab = nil
		render()
	end)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -10, 0, 10)
	close.Size = UDim2.fromOffset(40, 34)

	local scroller = Instance.new("ScrollingFrame")
	scroller.BackgroundTransparency = 1
	scroller.Position = UDim2.fromOffset(10, 52)
	scroller.Size = UDim2.new(1, -20, 1, -62)
	scroller.CanvasSize = UDim2.new()
	scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroller.ScrollBarThickness = 6
	scroller.Parent = frame
	local rows = Instance.new("UIListLayout")
	rows.SortOrder = Enum.SortOrder.LayoutOrder
	rows.Padding = UDim.new(0, 6)
	rows.Parent = scroller
	list = scroller
	panel = frame

	screen.Parent = player:WaitForChild("PlayerGui")
end

function ProgressionMenuController:Init() end

function ProgressionMenuController:Start()
	build()

	ClassSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			classData = data
			render()
		end
	end)
	ShopSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			shopData = data
			render()
		end
	end)
	RankSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.rank) ~= "number" then
			return
		end
		rankText = if type(data.nextPoints) == "number"
			then `Rank {data.rank} · {Format.Comma(data.points or 0)}/{Format.Comma(data.nextPoints)}`
			else `Rank {data.rank} (max)`
		render()
	end)
	-- The menu is a lobby tool; in the house it would sit over the objective list and invite
	-- mid-chase shopping that the server rejects anyway.
	RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		local inHouse = RoundView.InMatch(data, player.UserId) and (data.phase == "Active" or data.phase == "Countdown")
		for _, launcher in launchers do
			launcher.Visible = not inHouse
		end
		if inHouse and openTab then
			openTab = nil
			render()
		end
	end)
end

return ProgressionMenuController
