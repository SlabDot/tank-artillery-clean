--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local StickerConfig = require(ReplicatedStorage.Shared.Config.StickerConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.WeaponUpgradeConfig)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local LobbyPanels = require(script.Parent.Parent:WaitForChild("Lobby"):WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))
local ArenaArsenal = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("ArenaArsenal"))

local ArsenalSnapshot = Packet("ArsenalSnapshot")
local RequestArsenal = Packet("RequestArsenal")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local EquipLoadout = Packet("EquipLoadout")

local PANEL_NAME = "Weapons"
local GUI_NAME = "LobbyWeapons"
local ROOT_NAME = "Weapons"
local CARD_MARKER = "weapon_name"
local LOCKED_DIM = 0.55
local LOCKED_ICON_TRANSPARENCY = 0.5
local TAB_DIM = 0.45
local BLACK = Color3.new(0, 0, 0)
local TABS = {
	{ button = "first_button", id = "Weapons" },
	{ button = "second_button", id = "Explosions" },
	{ button = "third_button", id = "Emotes" },
}

type Entry = {
	name: string,
	status: string,
	color: Color3?,
	dimmed: boolean,
	image: string?,
	hideIcon: boolean?,
	onClick: (() -> ())?,
}

type Grid = {
	scroller: ScrollingFrame,
	row: GuiObject,
	card: GuiObject,
	perRow: number,
	rowOrigin: UDim2,
	rowStep: UDim2,
	cardOrigin: UDim2,
	cardStep: UDim2,
}

type Tab = { id: string, button: GuiObject, color: Color3 }

local WeaponsPanelController = {}

local janitor = Janitor.new()
local gridJanitor = Janitor.new()
local root: GuiObject? = nil
local countLabel: TextLabel? = nil
local grid: Grid? = nil
local tabs: { Tab } = {}
local currentTab = "Weapons"
local cosmetics: { [string]: any } = {}

local function setText(parent: Instance, name: string, text: string)
	local found = parent:FindFirstChild(name)
	if found and found:IsA("TextLabel") then
		found.Text = text
	end
end

local function colorOf(target: Instance): Color3
	if target:IsA("ImageLabel") or target:IsA("ImageButton") then
		return (target :: any).ImageColor3
	end
	return if target:IsA("GuiObject") then target.BackgroundColor3 else Color3.new(1, 1, 1)
end

local function tint(target: Instance, color: Color3)
	if target:IsA("ImageLabel") or target:IsA("ImageButton") then
		(target :: any).ImageColor3 = color
	elseif target:IsA("GuiObject") then
		target.BackgroundColor3 = color
	end
end

-- Authored cards and rows share names, so LayoutOrder and then position is the only order they have.
local function byOrder(a: GuiObject, b: GuiObject): boolean
	if a.LayoutOrder ~= b.LayoutOrder then
		return a.LayoutOrder < b.LayoutOrder
	end
	local pa, pb = a.Position, b.Position
	if pa.Y.Scale ~= pb.Y.Scale then
		return pa.Y.Scale < pb.Y.Scale
	end
	if pa.Y.Offset ~= pb.Y.Offset then
		return pa.Y.Offset < pb.Y.Offset
	end
	if pa.X.Scale ~= pb.X.Scale then
		return pa.X.Scale < pb.X.Scale
	end
	return pa.X.Offset < pb.X.Offset
end

local function sortedChildren(parent: Instance, keep: (Instance) -> boolean): { GuiObject }
	local found: { GuiObject } = {}
	for _, child in parent:GetChildren() do
		if child:IsA("GuiObject") and keep(child) then
			table.insert(found, child)
		end
	end
	table.sort(found, byOrder)
	return found
end

local function isRow(child: Instance): boolean
	return string.sub(child.Name, -4) == "_row"
end

local function isCard(child: Instance): boolean
	return child:FindFirstChild(CARD_MARKER) ~= nil
end

local function hasLayout(parent: Instance): boolean
	return parent:FindFirstChildWhichIsA("UIGridStyleLayout") ~= nil
end

local function stepBetween(a: GuiObject, b: GuiObject?, fallback: UDim2): UDim2
	if not b then
		return fallback
	end
	local pa, pb = a.Position, b.Position
	return UDim2.new(pb.X.Scale - pa.X.Scale, pb.X.Offset - pa.X.Offset, pb.Y.Scale - pa.Y.Scale, pb.Y.Offset - pa.Y.Offset)
end

local function offsetBy(origin: UDim2, step: UDim2, count: number): UDim2
	return UDim2.new(
		origin.X.Scale + step.X.Scale * count,
		origin.X.Offset + step.X.Offset * count,
		origin.Y.Scale + step.Y.Scale * count,
		origin.Y.Offset + step.Y.Offset * count
	)
end

local function captureGrid(scroller: ScrollingFrame): Grid?
	local rows = sortedChildren(scroller, isRow)
	local first = rows[1]
	if not first then
		return nil
	end
	local cards = sortedChildren(first, isCard)
	if not cards[1] then
		return nil
	end
	local rowTemplate = first:Clone()
	for _, child in rowTemplate:GetChildren() do
		if isCard(child) then
			child:Destroy()
		end
	end
	local captured: Grid = {
		scroller = scroller,
		row = rowTemplate,
		card = cards[1]:Clone(),
		perRow = #cards,
		rowOrigin = first.Position,
		rowStep = stepBetween(first, rows[2], UDim2.new(0, 0, first.Size.Y.Scale, first.Size.Y.Offset)),
		cardOrigin = cards[1].Position,
		cardStep = stepBetween(cards[1], cards[2], UDim2.new(cards[1].Size.X.Scale, cards[1].Size.X.Offset, 0, 0)),
	}
	for _, row in rows do
		row:Destroy()
	end
	if scroller.AutomaticCanvasSize == Enum.AutomaticSize.None then
		scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	end
	return captured
end

local function paintCard(card: GuiObject, entry: Entry)
	setText(card, "weapon_name", string.upper(entry.name))
	setText(card, "weapon_lvl", entry.status)
	if entry.color then
		tint(card, if entry.dimmed then entry.color:Lerp(BLACK, LOCKED_DIM) else entry.color)
	end
	local icon = card:FindFirstChild("weapon_icon")
	if icon and icon:IsA("ImageLabel") then
		if entry.image then
			icon.Image = entry.image
		end
		icon.Visible = not entry.hideIcon
		if entry.dimmed then
			icon.ImageTransparency = LOCKED_ICON_TRANSPARENCY
		end
	end
	local onClick = entry.onClick
	if onClick then
		card.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
				onClick()
			end
		end)
	end
end

local function fillGrid(entries: { Entry })
	gridJanitor:Cleanup()
	local layout = grid
	if not layout then
		return
	end
	local rowsLaidOut = hasLayout(layout.scroller)
	local cardsLaidOut = hasLayout(layout.row)
	local row: GuiObject? = nil
	for index, entry in entries do
		local column = (index - 1) % layout.perRow
		local rowIndex = (index - 1) // layout.perRow
		if column == 0 then
			local newRow = layout.row:Clone()
			newRow.Name = `row_{rowIndex + 1}`
			newRow.LayoutOrder = rowIndex + 1
			if not rowsLaidOut then
				newRow.Position = offsetBy(layout.rowOrigin, layout.rowStep, rowIndex)
			end
			newRow.Parent = layout.scroller
			gridJanitor:Add(newRow, "Destroy")
			row = newRow
		end
		local card = layout.card:Clone()
		card.Name = `card_{index}`
		card.LayoutOrder = column + 1
		if not cardsLaidOut then
			card.Position = offsetBy(layout.cardOrigin, layout.cardStep, column)
		end
		paintCard(card, entry)
		card.Parent = row
	end
end

local function isUnlocked(id: string): boolean
	local weapon = WeaponConfig.Weapons[id]
	if weapon == nil then
		return false
	end
	return (not weapon.paid and weapon.unlockLevel <= ArenaArsenal.level) or ArenaArsenal.unlocked[id] == true
end

local function weaponEntries(): ({ Entry }, string)
	local entries: { Entry } = {}
	local unlockedCount = 0
	for _, id in ArenaArsenal.Ordered() do
		local weapon = WeaponConfig.Weapons[id]
		local unlocked = isUnlocked(id)
		local level = Loader.WeaponLevelsController:GetLevel(id)
		local icon = ImagesConfig.Weapon(id)
		if unlocked then
			unlockedCount += 1
		end
		table.insert(entries, {
			name = weapon.name,
			status = if unlocked
				then `LVL {level}/{WeaponUpgradeConfig.MaxLevel}`
				elseif weapon.paid then "WAR CRATE"
				else `UNLOCK LV {weapon.unlockLevel}`,
			color = ArenaArsenal.RarityColor(id),
			dimmed = not unlocked,
			image = if icon ~= "" then icon else nil,
			onClick = if unlocked
				then function()
					Loader.WeaponBaseController:Show(id)
				end
				else nil,
		})
	end
	return entries, `{unlockedCount}/{#entries} WEAPONS`
end

local function explosionState(id: string, free: boolean): (boolean, boolean)
	local rows = cosmetics.explosions
	if type(rows) == "table" then
		for _, row in rows do
			if type(row) == "table" and row.id == id then
				return row.owned == true, row.equipped == true
			end
		end
	end
	local equipped = cosmetics.equippedExplosion or ExplosionConfig.Default
	return free, id == equipped
end

local function explosionEntries(): ({ Entry }, string)
	local entries: { Entry } = {}
	local ownedCount = 0
	for _, explosion in ExplosionConfig.Explosions do
		local id = explosion.id
		local owned, equipped = explosionState(id, explosion.free)
		if owned then
			ownedCount += 1
		end
		table.insert(entries, {
			name = explosion.name,
			status = if equipped then "EQUIPPED" elseif owned then "OWNED" else "LOCKED",
			color = SkinConfig.TierColors[explosion.tier],
			dimmed = not owned,
			hideIcon = true,
			onClick = if owned and not equipped
				then function()
					EquipLoadout:Fire({ kind = "Explosion", id = id })
				end
				else nil,
		})
	end
	return entries, `{ownedCount}/{#entries} EXPLOSIONS`
end

local function emoteEntries(): ({ Entry }, string)
	local entries: { Entry } = {}
	for index, sticker in StickerConfig.List do
		table.insert(entries, { name = `Sticker {index}`, status = "OWNED", dimmed = false, image = sticker.image })
	end
	return entries, `{#entries} EMOTES`
end

local function render()
	local frame = root
	if not frame or not frame.Visible then
		return
	end
	local entries: { Entry }, count: string
	if currentTab == "Explosions" then
		entries, count = explosionEntries()
	elseif currentTab == "Emotes" then
		entries, count = emoteEntries()
	else
		entries, count = weaponEntries()
	end
	if countLabel then
		countLabel.Text = count
	end
	fillGrid(entries)
end

local function selectTab(id: string)
	currentTab = id
	for _, tab in tabs do
		tint(tab.button, if tab.id == id then tab.color else tab.color:Lerp(BLACK, TAB_DIM))
	end
	render()
	local layout = grid
	if layout then
		UiMotion.StaggerChildren(layout.scroller)
	end
end

local function open()
	local frame = root
	if not frame then
		return
	end
	frame.Visible = true
	RequestArsenal:Fire({})
	RequestCosmetics:Fire({})
	selectTab(currentTab)
end

local function close()
	if root then
		root.Visible = false
	end
	gridJanitor:Cleanup()
end

local function bindTabs(buttonFrame: Instance?)
	if not buttonFrame then
		return
	end
	for _, spec in TABS do
		local button = buttonFrame:FindFirstChild(spec.button)
		if button and button:IsA("GuiButton") then
			table.insert(tabs, { id = spec.id, button = button :: GuiObject, color = colorOf(button) })
			janitor:Add(button.Activated:Connect(function()
				selectTab(spec.id)
			end), "Disconnect")
		end
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	local scroller = background and background:FindFirstChild("weapons_scrolling")
	if not frame or not frame:IsA("GuiObject") or not background or not scroller or not scroller:IsA("ScrollingFrame") then
		warn(`[WeaponsPanelController] {GUI_NAME}/{ROOT_NAME} is missing a part`)
		return false
	end
	grid = captureGrid(scroller)
	if not grid then
		warn(`[WeaponsPanelController] {GUI_NAME} has no first_row card to copy`)
		return false
	end
	frame.Visible = false
	root = frame
	local count = background:FindFirstChild("weapons_text")
	countLabel = if count and count:IsA("TextLabel") then count else nil
	bindTabs(background:FindFirstChild("button_frame"))

	local closeButton = background:FindFirstChild("close")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	return true
end

function WeaponsPanelController:Init() end

function WeaponsPanelController:Start()
	if not bind() then
		return
	end
	janitor:Add(gridJanitor, "Destroy")
	janitor:Add(ArsenalSnapshot.OnClientEvent:Connect(function(data: any)
		ArenaArsenal.Apply(data)
		render()
	end), "Disconnect")
	janitor:Add(CosmeticsSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			cosmetics = data
			render()
		end
	end), "Disconnect")
	janitor:Add(Loader.WeaponLevelsController.Changed:Connect(render) :: any, "Disconnect")

	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
	})
end

return WeaponsPanelController
