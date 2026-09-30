--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local ArenaArsenal = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("ArenaArsenal"))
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
	rarity: TextLabel?,
	blurbCard: Frame?,
	blurbLabel: TextLabel?,
} = {}
local tiles: { [string]: HudTypes.Tile } = {}
local sections: { [string]: Frame } = {}
local blurbToken = 0
local shownUnlocks = -1

function HudWeapons.HasAmmo(id: string): boolean
	return ArenaArsenal.HasAmmo(id, HudState.lastAmmo)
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
	local id = ArenaArsenal.Cycle(HudState.selectedWeapon, step, HudState.lastAmmo)
	if id then
		pickWeapon(id)
	end
end

local function damageText(weapon: WeaponConfig.Weapon): string
	return `DMG {weapon.damage}–{weapon.maxDamage}`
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
		textSize = 15,
		font = UiTheme.TitleFont,
	})
	btn.button.LayoutOrder = index
	btn.label.Size = UDim2.new(1, -52, 0, 22)
	btn.label.Position = UDim2.fromOffset(Grid.RarityStripe + 8, 6)
	btn.label.TextXAlignment = Enum.TextXAlignment.Left
	btn.label.TextTruncate = Enum.TextTruncate.AtEnd
	local stripe = UiTheme.Frame(
		btn.button,
		UDim2.new(0, Grid.RarityStripe, 1, -12),
		UDim2.fromOffset(4, 6),
		ArenaArsenal.RarityColor(id),
		"Rarity"
	)
	stripe.ZIndex = 2
	UiTheme.Corner(stripe, Radius.Round)
	local ammo = UiTheme.Label(btn.button, {
		size = UDim2.fromOffset(44, 22),
		position = UDim2.new(1, -8, 0, 6),
		anchor = Vector2.new(1, 0),
		textSize = 14,
		font = UiTheme.TitleFont,
		color = Colors.Accent,
		align = Enum.TextXAlignment.Right,
	})
	ammo.ZIndex = 2
	local stats = UiTheme.Label(btn.button, {
		text = damageText(weapon),
		size = UDim2.new(1, -16 - Grid.RarityStripe, 0, 14),
		position = UDim2.fromOffset(Grid.RarityStripe + 8, 32),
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

local function buildSection(list: ScrollingFrame, order: number, info: WeaponConfig.RarityInfo): Frame
	local section = UiTheme.Frame(list, UDim2.fromScale(1, 0), nil, nil, info.id)
	section.BackgroundTransparency = 1
	section.AutomaticSize = Enum.AutomaticSize.Y
	section.LayoutOrder = order
	UiTheme.New("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, section)
	local title = UiTheme.Label(section, {
		text = string.upper(info.name),
		size = UDim2.new(1, 0, 0, Grid.SectionTitle),
		textSize = 12,
		font = Enum.Font.GothamBlack,
		color = info.color,
		align = Enum.TextXAlignment.Left,
	})
	title.LayoutOrder = 1
	local body = UiTheme.Frame(section, UDim2.fromScale(1, 0), nil, nil, "Tiles")
	body.BackgroundTransparency = 1
	body.AutomaticSize = Enum.AutomaticSize.Y
	body.LayoutOrder = 2
	UiTheme.New("UIGridLayout", {
		CellSize = UDim2.fromOffset(Grid.TileSize.X, Grid.TileSize.Y),
		CellPadding = UDim2.fromOffset(Grid.Gap, Grid.Gap),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, body)
	sections[info.id] = section
	return body
end

local function buildList(frame: Frame): ScrollingFrame
	local list: ScrollingFrame = UiTheme.New("ScrollingFrame", {
		Name = "Weapons",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -Grid.Pad * 2, 1, -Grid.Pad * 2 - Grid.Title),
		Position = UDim2.fromOffset(Grid.Pad, Grid.Pad + Grid.Title),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = Grid.ScrollBar,
		ScrollBarImageColor3 = Colors.Muted,
		ZIndex = 10,
	}, frame)
	UiTheme.New("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, list)
	return list
end

function HudWeapons.BuildGrid(parent: Frame)
	local width = Grid.Columns * Grid.TileSize.X + (Grid.Columns - 1) * Grid.Gap + Grid.Pad * 2 + Grid.ScrollBar + 4
	local frame = HudWidgets.Panel(
		parent,
		"WeaponGrid",
		UDim2.fromOffset(width, Grid.Height),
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
	local list = buildList(frame)
	local bodies: { [string]: Frame } = {}
	for order, info in WeaponConfig.Rarities do
		bodies[info.id] = buildSection(list, order, info)
	end
	for index, id in ArenaArsenal.Ordered() do
		local body = bodies[WeaponConfig.Weapons[id].rarity]
		if body then
			buildTile(body, index, id)
		end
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

local function buildRarityTag(frame: Frame)
	local tag = UiTheme.Label(frame, {
		name = "Rarity",
		size = UDim2.new(1, -Dock.CenterX * 2, 0, Dock.FootHeight + 6),
		position = UDim2.fromOffset(Dock.CenterX, Dock.FootY - 3),
		textSize = 10,
		font = Enum.Font.GothamBlack,
		color = Colors.Muted,
	})
	ui.rarity = tag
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
	buildRarityTag(frame)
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

local function paintTiles(weaponId: string)
	local shown: { [string]: boolean } = {}
	for id, tile in tiles do
		local available = ArenaArsenal.IsAvailable(id, HudState.lastAmmo)
		tile.btn.button.Visible = available
		if available then
			shown[WeaponConfig.Weapons[id].rarity] = true
		end
		local selected = id == weaponId
		local stocked = HudWeapons.HasAmmo(id)
		tile.ammo.Text = ammoText(WeaponConfig.Weapons[id], HudState.lastAmmo[id] or 0)
		tile.ammo.TextColor3 = if stocked then Colors.Accent else Colors.Bad
		HudWidgets.SetEnabled(tile.btn, stocked, if selected then Colors.PanelLight else Palette.Cell)
		tile.btn.stroke.Color = if selected then Colors.Accent else Palette.Black
		tile.btn.stroke.Thickness = if selected then 2.5 else 1.5
		tile.btn.stroke.Transparency = if selected then 0 else 0.45
	end
	for rarity, section in sections do
		section.Visible = shown[rarity] == true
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
		ui.stats.Text = `{ammo}  ·  {damageText(weapon)}`
		ui.stats.TextColor3 = if available then Colors.Muted else Colors.Bad
	end
	if ui.rarity then
		ui.rarity.Text = string.upper(weapon.rarity)
		ui.rarity.TextColor3 = ArenaArsenal.RarityColor(weapon.id)
	end
	paintTiles(view.weaponId)
	if weapon.id ~= HudState.shownWeapon then
		HudState.shownWeapon = weapon.id
		showBlurb(weapon.id)
	end
end

return HudWeapons
