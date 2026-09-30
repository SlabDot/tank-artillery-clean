--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudState = require(script.Parent.HudState)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)
local HudWidgets = require(script.Parent.HudWidgets)

local Colors = UiTheme.Colors
local Palette = HudStyle.Palette
local Radius = HudStyle.Radius
local Dock = HudStyle.Dock
local Grid = HudStyle.Grid

local HudWeapons = {}

local ui: {
	grid: Frame?,
	dismiss: TextButton?,
	name: HudTypes.Btn?,
	stats: TextLabel?,
	caret: TextLabel?,
	blurbCard: Frame?,
	blurbLabel: TextLabel?,
} = {}
local pips: { [string]: Frame } = {}
local tiles: { [string]: HudTypes.Tile } = {}
local blurbToken = 0

function HudWeapons.HasAmmo(id: string): boolean
	local weapon = WeaponConfig.Weapons[id]
	return weapon ~= nil and (weapon.ammo == nil or (HudState.lastAmmo[id] or 0) > 0)
end

function HudWeapons.SetGridOpen(open: boolean)
	if ui.grid then
		ui.grid.Visible = open
	end
	if ui.dismiss then
		ui.dismiss.Visible = open
	end
	if ui.caret then
		ui.caret.Text = if open then "▾" else "▴"
	end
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

local function cycleWeapon(step: number)
	local order = WeaponConfig.Order
	local index = table.find(order, HudState.selectedWeapon) or 1
	for offset = 1, #order do
		local id = order[(index - 1 + step * offset) % #order + 1]
		if HudWeapons.HasAmmo(id) then
			pickWeapon(id)
			return
		end
	end
end

function HudWeapons.BuildDismiss(host: Frame)
	local button: TextButton = UiTheme.New("TextButton", {
		Name = "Dismiss",
		Text = "",
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ZIndex = 5,
	}, host)
	button.Activated:Connect(function()
		HudWeapons.SetGridOpen(false)
	end)
	ui.dismiss = button
end

local function buildTile(body: Frame, index: number, id: string)
	local weapon = WeaponConfig.Weapons[id]
	local btn = HudWidgets.MakeButton(body, {
		name = id,
		text = weapon.name,
		color = Palette.Cell,
		textSize = 16,
		font = UiTheme.TitleFont,
	})
	btn.button.LayoutOrder = index
	btn.label.Size = UDim2.new(1, -48, 0, 24)
	btn.label.Position = UDim2.fromOffset(8, 6)
	btn.label.TextXAlignment = Enum.TextXAlignment.Left
	btn.label.TextTruncate = Enum.TextTruncate.AtEnd
	local ammo = UiTheme.Label(btn.button, {
		size = UDim2.fromOffset(44, 24),
		position = UDim2.new(1, -8, 0, 6),
		anchor = Vector2.new(1, 0),
		textSize = 14,
		font = UiTheme.TitleFont,
		color = Colors.Accent,
		align = Enum.TextXAlignment.Right,
	})
	ammo.ZIndex = 2
	local stats = UiTheme.Label(btn.button, {
		text = `DMG {weapon.damage}  ·  BLAST {weapon.radius}`,
		size = UDim2.new(1, -16, 0, 14),
		position = UDim2.fromOffset(8, 36),
		textSize = 11,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	stats.ZIndex = 2
	HudWidgets.OnClick(btn, function()
		if HudWeapons.HasAmmo(id) then
			pickWeapon(id)
		end
	end)
	tiles[id] = { btn = btn, ammo = ammo }
end

function HudWeapons.BuildGrid(parent: Frame)
	local rows = math.ceil(#WeaponConfig.Order / Grid.Columns)
	local width = Grid.Columns * Grid.TileSize.X + (Grid.Columns - 1) * Grid.Gap + Grid.Pad * 2
	local height = Grid.Title + rows * Grid.TileSize.Y + (rows - 1) * Grid.Gap + Grid.Pad * 2
	local frame = HudWidgets.Panel(
		parent,
		"WeaponGrid",
		UDim2.fromOffset(width, height),
		UDim2.fromOffset(Dock.WeaponCenterX, Dock.TabHeight - 6),
		Palette.Panel,
		Radius.Panel
	)
	frame.AnchorPoint = Vector2.new(0.5, 1)
	frame.Visible = false
	frame.ZIndex = 10
	UiTheme.Label(frame, {
		text = "CHOOSE WEAPON",
		size = UDim2.new(1, -Grid.Pad * 2, 0, Grid.Title),
		position = UDim2.fromOffset(Grid.Pad, Grid.Pad - 4),
		textSize = 12,
		font = Enum.Font.GothamBlack,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	local body = UiTheme.Frame(
		frame,
		UDim2.new(1, -Grid.Pad * 2, 1, -Grid.Pad * 2 - Grid.Title),
		UDim2.fromOffset(Grid.Pad, Grid.Pad + Grid.Title),
		nil,
		"Tiles"
	)
	body.BackgroundTransparency = 1
	UiTheme.New("UIGridLayout", {
		CellSize = UDim2.fromOffset(Grid.TileSize.X, Grid.TileSize.Y),
		CellPadding = UDim2.fromOffset(Grid.Gap, Grid.Gap),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, body)
	for index, id in WeaponConfig.Order do
		buildTile(body, index, id)
	end
	ui.grid = frame
end

function HudWeapons.BuildBlurb(parent: Frame)
	local card = HudWidgets.Panel(
		parent,
		"Blurb",
		UDim2.fromOffset(Dock.WeaponWidth + 40, 0),
		UDim2.fromOffset(Dock.WeaponCenterX, Dock.TabHeight - 6),
		Palette.Panel,
		Radius.Cell
	)
	card.AnchorPoint = Vector2.new(0.5, 1)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.Visible = false
	card.ZIndex = 9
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
	ui.blurbCard = card
end

local function buildNameButton(frame: Frame)
	local name = HudWidgets.MakeButton(frame, {
		name = "WeaponName",
		text = "",
		color = Colors.Ink,
		size = UDim2.new(1, -Dock.CenterX * 2, 0, Dock.ContentHeight),
		position = UDim2.fromOffset(Dock.CenterX, Dock.ContentY),
		font = UiTheme.TitleFont,
	})
	name.label.Size = UDim2.new(1, -24, 0, 28)
	name.label.Position = UDim2.fromOffset(12, 6)
	HudWidgets.FitText(name.label, 22)
	HudWidgets.OnClick(name, function()
		HudWeapons.SetGridOpen(not (ui.grid and ui.grid.Visible))
	end)
	ui.name = name
	local stats = UiTheme.Label(name.button, {
		size = UDim2.new(1, -12, 0, 14),
		position = UDim2.fromOffset(6, 38),
		textSize = 11,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
	})
	stats.ZIndex = 2
	ui.stats = stats
	local caret = UiTheme.Label(name.button, {
		text = "▴",
		size = UDim2.fromOffset(14, 14),
		position = UDim2.new(1, -4, 0, 3),
		anchor = Vector2.new(1, 0),
		textSize = 11,
		color = Colors.Muted,
	})
	caret.ZIndex = 2
	ui.caret = caret
end

local function buildPips(frame: Frame)
	local row = UiTheme.Frame(
		frame,
		UDim2.new(1, -Dock.CenterX * 2, 0, Grid.PipSize.Y),
		UDim2.fromOffset(Dock.CenterX, Dock.FootY),
		nil,
		"Pips"
	)
	row.BackgroundTransparency = 1
	UiTheme.New("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 5),
	}, row)
	for index, id in WeaponConfig.Order do
		local pip = UiTheme.Frame(row, UDim2.fromOffset(Grid.PipSize.X, Grid.PipSize.Y), nil, Colors.Stroke, id)
		pip.LayoutOrder = index
		UiTheme.Corner(pip, Radius.Round)
		pips[id] = pip
	end
end

function HudWeapons.BuildCell(parent: Frame, x: number)
	local frame = HudWidgets.Cell(parent, "Weapon", x, Dock.WeaponWidth, "WEAPON")
	local prev = HudWidgets.MakeButton(frame, HudWidgets.ArrowSpec("PrevWeapon", "◀", true))
	HudWidgets.OnClick(prev, function()
		cycleWeapon(-1)
	end)
	local nextBtn = HudWidgets.MakeButton(frame, HudWidgets.ArrowSpec("NextWeapon", "▶", false))
	HudWidgets.OnClick(nextBtn, function()
		cycleWeapon(1)
	end)
	buildNameButton(frame)
	buildPips(frame)
end

local function showBlurb(id: string)
	local card, label = ui.blurbCard, ui.blurbLabel
	local weapon = WeaponConfig.Weapons[id]
	if not card or not label or not weapon or (ui.grid and ui.grid.Visible) then
		return
	end
	blurbToken += 1
	local token = blurbToken
	label.Text = `<b>{weapon.name}</b>  {weapon.blurb}`
	card.Visible = true
	task.delay(HudStyle.Timing.BlurbSeconds, function()
		if blurbToken == token then
			card.Visible = false
		end
	end)
end

local function ammoText(weapon: WeaponConfig.Weapon, ammo: number): string
	if weapon.ammo == nil then
		return "∞"
	end
	return if ammo > 0 then `x{ammo}` else "EMPTY"
end

local function ammoChanged(ammo: { [string]: number }): boolean
	local lastAmmo = HudState.lastAmmo
	local dirty = false
	for _, id in WeaponConfig.Order do
		local count = ammo[id] or 0
		if lastAmmo[id] ~= count then
			lastAmmo[id] = count
			dirty = true
		end
	end
	return dirty
end

local function paintTiles(weaponId: string)
	for id, tile in tiles do
		local selected = id == weaponId
		local stocked = HudWeapons.HasAmmo(id)
		tile.ammo.Text = ammoText(WeaponConfig.Weapons[id], HudState.lastAmmo[id] or 0)
		tile.ammo.TextColor3 = if stocked then Colors.Accent else Colors.Bad
		HudWidgets.SetEnabled(tile.btn, stocked, if selected then Colors.PanelLight else Palette.Cell)
		tile.btn.stroke.Color = if selected then Colors.Accent else Palette.Black
		tile.btn.stroke.Thickness = if selected then 2.5 else 1.5
		tile.btn.stroke.Transparency = if selected then 0 else 0.45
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
	local available = HudWeapons.HasAmmo(weapon.id)
	if ui.name then
		HudWidgets.SetText(ui.name.label, weapon.name)
		ui.name.label.TextColor3 = if available then Colors.Text else Colors.Bad
	end
	if ui.stats then
		local ammo = ammoText(weapon, HudState.lastAmmo[weapon.id] or 0)
		ui.stats.Text = `{ammo}  ·  DMG {weapon.damage}  ·  BLAST {weapon.radius}`
		ui.stats.TextColor3 = if available then Colors.Muted else Colors.Bad
	end
	for id, pip in pips do
		local selected = id == view.weaponId
		pip.BackgroundColor3 = if selected then Colors.Accent else Colors.Stroke
		pip.BackgroundTransparency = if selected or HudWeapons.HasAmmo(id) then 0 else 0.65
	end
	paintTiles(view.weaponId)
	if weapon.id ~= HudState.shownWeapon then
		HudState.shownWeapon = weapon.id
		showBlurb(weapon.id)
	end
end

return HudWeapons
