--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.WeaponUpgradeConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local ArenaArsenal = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("ArenaArsenal"))
local HudFx = require(script.Parent.HudFx)
local HudScale = require(script.Parent.HudScale)
local HudState = require(script.Parent.HudState)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)
local HudWidgets = require(script.Parent.HudWidgets)

local TILES_PER_ROW = 6

local Colors = UiTheme.Colors
local Palette = HudStyle.Palette
local Radius = HudStyle.Radius
local Inventory = HudStyle.Inventory
local Motion = HudStyle.Motion

local HudWeapons = {}

local ui: {
	root: GuiObject?,
	rootHome: UDim2?,
	dismiss: GuiButton?,
	list: ScrollingFrame?,
	rowTemplate: Frame?,
	tileTemplate: ImageLabel?,
	button: GuiButton?,
	name: TextLabel?,
	nameColor: Color3?,
	level: TextLabel?,
	blurbCard: Frame?,
	blurbLabel: TextLabel?,
} = {}
local tiles: { [string]: HudTypes.Tile } = {}
local rows: { Frame } = {}
local layoutKey = ""
local shownOrder: { string } = {}
local gridOpen = false
local blurbToken = 0
local shownUnlocks = -1

function HudWeapons.HasAmmo(id: string): boolean
	return ArenaArsenal.HasAmmo(id, HudState.lastAmmo)
end

function HudWeapons.IsOpen(): boolean
	return gridOpen
end

-- The tiles sit at the bottom of a full-screen frame, so the frame is lifted until they clear the bottom bar.
local function liftAboveDock(root: GuiObject)
	local authored, dock = ui.rootHome, HudState.dockRoot
	if not authored or not dock then
		return
	end
	root.Position = authored
	local overlap = root.AbsolutePosition.Y + root.AbsoluteSize.Y - dock.AbsolutePosition.Y
	HudFx.SetHome(root, authored - UDim2.fromOffset(0, math.max(0, overlap) + Inventory.DockGap))
end

local function animateOpen(root: GuiObject)
	liftAboveDock(root)
	HudFx.SlideIn(root, UDim2.fromOffset(0, Motion.InventoryRise), 0)
	for index, id in shownOrder do
		local tile = tiles[id]
		if tile then
			HudFx.Pop(tile.root, Motion.TilePop, index * Motion.StaggerSeconds)
		end
	end
end

function HudWeapons.SetGridOpen(open: boolean)
	local root, list = ui.root, ui.list
	local wasOpen = gridOpen
	gridOpen = open
	if root and open and not wasOpen then
		root.Visible = true
		animateOpen(root)
	elseif root and not open and wasOpen then
		HudFx.SlideOut(root, UDim2.fromOffset(0, Motion.InventoryRise), function()
			if not gridOpen then
				root.Visible = false
			end
		end)
	end
	if ui.dismiss then
		ui.dismiss.Visible = open
	end
	if open and list then
		list.CanvasPosition = Vector2.zero
	end
	HudState.bottomCover = if open then list else nil
	if open and ui.blurbCard then
		ui.blurbCard.Visible = false
	end
end

local function pickWeapon(id: string)
	local current = HudState.handlers
	if current and WeaponConfig.Weapons[id] then
		current.weapon(id)
	end
	HudWeapons.SetGridOpen(false)
end

local function makeTile(template: ImageLabel, id: string): HudTypes.Tile?
	local weapon = WeaponConfig.Weapons[id]
	local root = template:Clone()
	root.Name = id
	root.ImageColor3 = ArenaArsenal.RarityColor(id)
	local name = root:FindFirstChild("name_label")
	local count = root:FindFirstChild("number_label")
	if not name or not count or not name:IsA("TextLabel") or not count:IsA("TextLabel") then
		root:Destroy()
		return nil
	end
	name.Text = string.upper(weapon.name)
	name.TextScaled = true
	local hit: TextButton = UiTheme.New("TextButton", {
		Name = "Hit",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = root.ZIndex + 2,
	}, root)
	hit.Activated:Connect(function()
		if HudWeapons.HasAmmo(id) then
			pickWeapon(id)
		end
	end)
	HudWidgets.PressFeedback(hit, root)
	return { root = root, name = name, count = count, pop = UiTheme.New("UIScale", { Name = "Selected" }, root) }
end

local function fitRowGap(list: ScrollingFrame, layout: UIListLayout)
	-- A scale padding would grow with the automatic canvas, so it is pinned to the visible height instead.
	local function apply()
		layout.Padding = UDim.new(0, math.floor(list.AbsoluteSize.Y * Inventory.RowGap))
	end
	list:GetPropertyChangedSignal("AbsoluteSize"):Connect(apply)
	apply()
end

function HudWeapons.Bind(gui: Instance)
	local root = HudWidgets.Find(gui, "Weapons_Bottom_frame")
	local list = root and HudWidgets.Find(root, "Weapons")
	local firstRow = list and HudWidgets.Find(list, "First_Row")
	local tile = firstRow and HudWidgets.Find(firstRow, "Weapon_label")
	if not root or not list or not firstRow or not tile or not list:IsA("ScrollingFrame") then
		return
	end
	ui.root, ui.list = root, list
	ui.rootHome = root.Position
	ui.tileTemplate = tile:Clone()
	local rowTemplate = firstRow:Clone()
	for _, child in rowTemplate:GetChildren() do
		if child.Name == "Weapon_label" then
			child:Destroy()
		end
	end
	ui.rowTemplate = rowTemplate
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local layout = list:FindFirstChildOfClass("UIListLayout")
	if layout then
		fitRowGap(list, layout)
	end
	-- Sits beside the root, not in it: the root's UIListLayout would stack it above the tiles.
	local dismiss: TextButton = UiTheme.New("TextButton", {
		Name = "Dismiss",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ZIndex = root.ZIndex - 1,
	}, gui)
	dismiss.Activated:Connect(function()
		HudWeapons.SetGridOpen(false)
	end)
	ui.dismiss = dismiss
	for _, id in ArenaArsenal.Ordered() do
		tiles[id] = makeTile(ui.tileTemplate :: ImageLabel, id)
	end
	root.Visible = false
end

local function placeAbove(holder: GuiObject)
	local button, host, battle = ui.button, HudState.root, HudState.dockRoot
	if not button or not host or not battle then
		return
	end
	local half = holder.AbsoluteSize.X / 2
	local x = button.AbsolutePosition.X + button.AbsoluteSize.X / 2 - host.AbsolutePosition.X
	x = math.clamp(x, half + HudStyle.Edge, math.max(half + HudStyle.Edge, host.AbsoluteSize.X - half - HudStyle.Edge))
	local y = battle.AbsolutePosition.Y - host.AbsolutePosition.Y - HudStyle.Overlay.AboveDock
	holder.Position = UDim2.fromOffset(x, y)
end

function HudWeapons.BuildBlurb(host: Frame)
	local size = Vector2.new(HudStyle.Overlay.BlurbWidth, 0)
	local holder = HudScale.Holder(host, "Blurb", size, UDim2.new(), Vector2.new(0.5, 1))
	holder.Visible = false
	local card = HudWidgets.Panel(holder, "Card", UDim2.fromScale(1, 0), nil, Palette.Panel, Radius.Cell)
	card.AnchorPoint = Vector2.new(0.5, 1)
	card.Position = UDim2.fromScale(0.5, 1)
	card.AutomaticSize = Enum.AutomaticSize.Y
	UiTheme.Padding(card, 10)
	local label = UiTheme.Label(card, {
		size = UDim2.fromScale(1, 0),
		textSize = 13,
		font = UiTheme.BodyFont,
		wrap = true,
	})
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.RichText = true
	ui.blurbLabel = label
	ui.blurbCard = holder
end

local function bindToggle(button: GuiButton)
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		local open = not HudWeapons.IsOpen()
		if open then
			Sfx.Play("Weapon_Select")
		end
		HudWeapons.SetGridOpen(open)
	end)
end

function HudWeapons.BindButtons(weaponButton: GuiButton?, inventoryButton: GuiButton?)
	if weaponButton then
		ui.button = weaponButton
		local name = HudWidgets.Find(weaponButton, "weapon_text_1")
		ui.name = name
		ui.nameColor = name and name.TextColor3
		ui.level = HudWidgets.Find(weaponButton, "weapon_text_2")
		bindToggle(weaponButton)
	end
	if inventoryButton then
		bindToggle(inventoryButton)
	end
end

local function showBlurb(id: string)
	local card, label = ui.blurbCard, ui.blurbLabel
	local weapon = WeaponConfig.Weapons[id]
	if not card or not label or not weapon or HudWeapons.IsOpen() then
		return
	end
	blurbToken += 1
	local token = blurbToken
	label.Text = `<b>{weapon.name}</b>  {weapon.blurb}`
	placeAbove(card)
	card.Visible = true
	task.delay(HudStyle.Timing.BlurbSeconds, function()
		if blurbToken == token then
			card.Visible = false
		end
	end)
end

local function ammoText(weapon: WeaponConfig.Weapon, ammo: number): string
	return if weapon.ammo == nil then "∞" else tostring(ammo)
end

-- Mirrors the server's ammo table exactly: a missing key means the weapon did not come to this match.
local function ammoChanged(ammo: { [string]: number }): boolean
	local lastAmmo = HudState.lastAmmo
	local dirty = false
	for id in WeaponConfig.Weapons do
		local count = ammo[id]
		if lastAmmo[id] ~= count then
			lastAmmo[id] = count
			dirty = true
		end
	end
	if ArenaArsenal.version ~= shownUnlocks then
		shownUnlocks = ArenaArsenal.version
		dirty = true
	end
	return dirty
end

local function rowAt(index: number): Frame?
	local existing = rows[index]
	if existing then
		return existing
	end
	local template, list = ui.rowTemplate, ui.list
	if not template or not list then
		return nil
	end
	local row = template:Clone()
	row.Name = `Row{index}`
	row.LayoutOrder = index
	row.Parent = list
	rows[index] = row
	return row
end

local function layoutTiles(available: { string })
	local key = table.concat(available, ",")
	if key == layoutKey then
		return
	end
	layoutKey = key
	shownOrder = table.clone(available)
	for _, tile in tiles do
		tile.root.Parent = nil
	end
	for index, id in available do
		local tile = tiles[id]
		local row = rowAt(math.ceil(index / TILES_PER_ROW))
		if tile and row then
			tile.root.LayoutOrder = index
			tile.root.Parent = row
		end
	end
	for index = #rows, math.ceil(#available / TILES_PER_ROW) + 1, -1 do
		rows[index]:Destroy()
		rows[index] = nil
	end
end

local function paintTiles(weaponId: string)
	local available = {}
	for _, id in ArenaArsenal.Ordered() do
		if tiles[id] and ArenaArsenal.IsAvailable(id, HudState.lastAmmo) then
			table.insert(available, id)
		end
	end
	layoutTiles(available)
	for _, id in available do
		local tile = tiles[id]
		local stocked = HudWeapons.HasAmmo(id)
		local fade = if stocked then 0 else Inventory.EmptyFade
		tile.count.Text = ammoText(WeaponConfig.Weapons[id], HudState.lastAmmo[id] or 0)
		tile.root.ImageTransparency = fade
		tile.name.TextTransparency = fade
		tile.count.TextTransparency = fade
		tile.name.TextColor3 = if id == weaponId then Colors.Accent else Palette.White
		tile.pop.Scale = if id == weaponId then Inventory.SelectedScale else 1
	end
end

function HudWeapons.Paint(view: HudTypes.View)
	local ammoDirty = ammoChanged(view.ammo)
	if not HudState.Changed("weapon", view.weaponId) and not ammoDirty then
		return
	end
	HudState.selectedWeapon = view.weaponId
	local weapon = WeaponConfig.Weapons[view.weaponId]
	if not weapon then
		return
	end
	local name = ui.name
	if name then
		HudWidgets.SetText(name, string.upper(weapon.name))
		name.TextColor3 = if HudWeapons.HasAmmo(weapon.id) then ui.nameColor or Colors.Text else Colors.Bad
	end
	if ui.level then
		local levels = Loader.WeaponLevelsController
		local level = if levels then levels:GetLevel(weapon.id) else 1
		HudWidgets.SetText(ui.level, `LVL {level}/{WeaponUpgradeConfig.MaxLevel}`)
	end
	paintTiles(view.weaponId)
	if weapon.id ~= HudState.shownWeapon then
		if HudState.shownWeapon ~= "" and ui.button then
			HudFx.Punch(ui.button, Motion.WeaponPunch)
		end
		HudState.shownWeapon = weapon.id
		showBlurb(weapon.id)
	end
end

function HudWeapons.Reset()
	layoutKey = ""
	for _, tile in tiles do
		tile.root.Parent = nil
	end
	for index = #rows, 1, -1 do
		rows[index]:Destroy()
		rows[index] = nil
	end
end

return HudWeapons
