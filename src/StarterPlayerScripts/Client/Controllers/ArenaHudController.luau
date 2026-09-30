--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local Colors = UiTheme.Colors

local DISPLAY_ORDER = 20
local REFERENCE_WIDTH = 1000
local REFERENCE_HEIGHT = 600
local MIN_SCALE = 0.6
local MAX_SCALE = 1.35
local TOUCH_MIN_SCALE = 0.8
local DOCK_MAX_HEIGHT = 0.3
local EDGE = 8

local DOCK_PAD = 8
local CELL_GAP = 8
local CELL_HEIGHT = 96
local DOCK_HEIGHT = CELL_HEIGHT + DOCK_PAD * 2
local MOVE_WIDTH = 200
local WEAPON_WIDTH = 262
local DIAL_WIDTH = 160
local FIRE_WIDTH = 140
local DOCK_WIDTH = MOVE_WIDTH + WEAPON_WIDTH + DIAL_WIDTH * 2 + FIRE_WIDTH + CELL_GAP * 4 + DOCK_PAD * 2
local TAB_HEIGHT = 26
local TAB_OVERLAP = 12
local DOCK_TOTAL_HEIGHT = DOCK_HEIGHT + TAB_HEIGHT
local HEALTH_TAB_WIDTH = 240
local HINT_TAB_WIDTH = 410
local HEADER_HEIGHT = 16
local CONTENT_Y = 20
local CONTENT_HEIGHT = 60
local FOOT_Y = 85
local FOOT_HEIGHT = 6
local ARROW_WIDTH = 46
local SIDE_INSET = 6
local CENTER_X = SIDE_INSET + ARROW_WIDTH + 4
local WEAPON_CENTER_X = DOCK_PAD + MOVE_WIDTH + CELL_GAP + WEAPON_WIDTH / 2

local TOP_WIDTH = 420
local TOP_HEIGHT = 50
local WIND_WIDTH = 116
local TIMER_SIZE = 40
local CHIP_SIZE = Vector2.new(132, 38)
local CHIP_COLUMNS = 2
local CHIP_GAP = 6
local CHIPS_WIDTH = CHIP_SIZE.X * CHIP_COLUMNS + CHIP_GAP * (CHIP_COLUMNS - 1)
local LEAVE_SIZE = Vector2.new(100, 40)
local TOP_ROW_WIDTH = TOP_WIDTH + 2 * (CHIPS_WIDTH + EDGE * 3)
local CALLOUT_SIZE = Vector2.new(460, 110)
local SPECTATE_SIZE = Vector2.new(280, 36)

local TILE_SIZE = Vector2.new(128, 62)
local GRID_COLUMNS = 3
local GRID_GAP = 6
local GRID_PAD = 10
local GRID_TITLE = 22
local PIP_SIZE = Vector2.new(16, 6)

local BLURB_SECONDS = 4
local CALLOUT_SECONDS = 1.4
local URGENT_SECONDS = 5
local URGENT_FRACTION = 0.25
local TURN_BAR_STEPS = 200
local WIND_ARROWS = 3
local HEALTH_WARN = 0.5
local HEALTH_LOW = 0.25
local PRESS_SCALE = 0.93
local PRESS_TIME = 0.08
local HOVER_TRANSPARENCY = 0.88
local DISABLED_TEXT = 0.55

local BUTTON_RADIUS = UDim.new(0, 8)
local CELL_RADIUS = UDim.new(0, 10)
local PANEL_RADIUS = UDim.new(0, 14)
local ROUND = UDim.new(0.5, 0)

local PANEL_COLOR = Color3.fromRGB(38, 46, 66)
local PANEL_SHADE = Color3.fromRGB(135, 140, 158)
local CELL_COLOR = Color3.fromRGB(28, 34, 50)
local CELL_STROKE = Color3.fromRGB(78, 92, 124)
local BUTTON_COLOR = Color3.fromRGB(66, 80, 114)
local BUTTON_SHADE = Color3.fromRGB(175, 178, 192)
local DISABLED_COLOR = Color3.fromRGB(46, 52, 66)
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local FIRE_COLOR = Color3.fromRGB(246, 124, 36)
local FIRE_GLOW = Color3.fromRGB(255, 178, 64)
local FUEL_COLOR = Color3.fromRGB(240, 190, 70)
local HEALTH_COLOR = Color3.fromRGB(96, 214, 120)
local HEALTH_WARN_COLOR = Color3.fromRGB(240, 190, 70)
local HEALTH_LOW_COLOR = Color3.fromRGB(226, 84, 76)
local POWER_COLOR = Color3.fromRGB(255, 150, 70)
local ANGLE_COLOR = Color3.fromRGB(90, 200, 250)
local LEAVE_COLOR = Color3.fromRGB(120, 54, 58)
local WIND_STEPS = {
	{ at = 0, word = "calm", color = Colors.Muted },
	{ at = 4, word = "breezy", color = Color3.fromRGB(90, 200, 250) },
	{ at = 9, word = "gusty", color = Color3.fromRGB(240, 190, 70) },
	{ at = 13, word = "howling", color = Color3.fromRGB(226, 84, 76) },
}
local KEY_HINTS = "A/D move  ·  ←/→ angle  ·  ↑/↓ power  ·  Q/E weapon  ·  Space fire"

export type TankRow = {
	userId: number,
	name: string,
	color: Color3,
	team: number,
	health: number,
	maxHealth: number,
	alive: boolean,
}

export type View = {
	banner: string,
	myTurn: boolean,
	turnFraction: number,
	wind: number,
	participant: boolean,
	alive: boolean,
	canFire: boolean,
	health: number,
	maxHealth: number,
	fuel: number,
	maxFuel: number,
	angle: number,
	power: number,
	weaponId: string,
	ammo: { [string]: number },
	rows: { TankRow },
	meUserId: number,
}

export type Handlers = {
	hold: (key: string, value: number) -> (),
	fire: () -> (),
	weapon: (id: string) -> (),
	leave: () -> (),
}

type ScaleKind = "base" | "top" | "dock"
type Btn = { button: TextButton, label: TextLabel, stroke: UIStroke, color: Color3, enabled: boolean }
type ButtonSpec = {
	name: string,
	text: string,
	color: Color3,
	size: UDim2?,
	position: UDim2?,
	anchor: Vector2?,
	textSize: number?,
	font: Enum.Font?,
}
type Chip = {
	root: Frame,
	name: TextLabel,
	bar: UiTheme.Bar,
	marker: Frame,
	stroke: UIStroke,
	health: number,
	alive: boolean,
	active: boolean,
	me: boolean,
	painted: boolean,
}
type ChipKey = { userId: number, team: number, name: string }
type Dial = { value: TextLabel, bar: UiTheme.Bar }
type Tile = { btn: Btn, ammo: TextLabel }

local ArenaHudController = {}

local janitor = Janitor.new()
local handlers: Handlers? = nil
local keyboard = false
local hoverEnabled = false
local scaled: { [UIScale]: ScaleKind } = {}
local cache: { [string]: any } = {}
local controls: { Btn } = {}
local dimmables: { TextLabel } = {}
local holding: { [TextButton]: string } = {}

local root: Frame? = nil
local dockRoot: Frame? = nil
local spectate: Frame? = nil
local spectateLabel: TextLabel? = nil
local whoLabel: TextLabel? = nil
local hintLabel: TextLabel? = nil
local timerBadge: Frame? = nil
local timerText: TextLabel? = nil
local timerPulse: UIScale? = nil
local timerTween: Tween? = nil
local turnBar: UiTheme.Bar? = nil
local windValue: TextLabel? = nil
local windWord: TextLabel? = nil
local windFill: Frame? = nil
local healthText: TextLabel? = nil
local healthBar: UiTheme.Bar? = nil
local healthFlash: Frame? = nil
local fuelText: TextLabel? = nil
local fuelBar: UiTheme.Bar? = nil
local powerDial: Dial? = nil
local angleDial: Dial? = nil
local fireBtn: Btn? = nil
local fireGlow: Frame? = nil
local fireTween: Tween? = nil
local weaponName: Btn? = nil
local weaponStats: TextLabel? = nil
local weaponCaret: TextLabel? = nil
local weaponPips: { [string]: Frame } = {}
local grid: Frame? = nil
local dismiss: TextButton? = nil
local tiles: { [string]: Tile } = {}
local blurbCard: Frame? = nil
local blurbLabel: TextLabel? = nil
local blurbToken = 0
local callout: Frame? = nil
local calloutPop: UIScale? = nil
local calloutTitle: TextLabel? = nil
local calloutStroke: UIStroke? = nil
local calloutSub: TextLabel? = nil
local calloutToken = 0
local playerList: Frame? = nil
local chips: { [number]: Chip } = {}
local chipKeys: { ChipKey } = {}
local lastAmmo: { [string]: number } = {}
local selectedWeapon = WeaponConfig.Default
local shownWeapon = ""
local activeUserId: number? = nil

local function changed(key: string, value: any): boolean
	if cache[key] == value then
		return false
	end
	cache[key] = value
	return true
end

local function setText(label: TextLabel, text: string)
	if label.Text ~= text then
		label.Text = text
	end
end

local function viewScales(): (number, number, number)
	local camera = Workspace.CurrentCamera
	local view = if camera then camera.ViewportSize else Vector2.new(REFERENCE_WIDTH, REFERENCE_HEIGHT)
	local base = math.clamp(math.min(view.X / REFERENCE_WIDTH, view.Y / REFERENCE_HEIGHT), MIN_SCALE, MAX_SCALE)
	if UserInputService.TouchEnabled then
		base = math.max(base, TOUCH_MIN_SCALE)
	end
	local top = math.min(base, (view.X - EDGE) / TOP_ROW_WIDTH)
	local dock = math.min(base, (view.X - EDGE * 2) / DOCK_WIDTH, view.Y * DOCK_MAX_HEIGHT / DOCK_TOTAL_HEIGHT)
	return math.min(base, (view.X - EDGE * 2) / CALLOUT_SIZE.X), top, dock
end

local function applyScales()
	local base, top, dock = viewScales()
	for scale, kind in scaled do
		scale.Scale = if kind == "dock" then dock elseif kind == "top" then top else base
	end
end

local function watchCamera()
	local camera = Workspace.CurrentCamera
	if camera then
		janitor:Add(camera:GetPropertyChangedSignal("ViewportSize"):Connect(applyScales), "Disconnect", "Viewport")
	end
	applyScales()
end

local function holder(
	parent: Instance,
	name: string,
	size: Vector2,
	position: UDim2,
	anchor: Vector2,
	kind: ScaleKind
): Frame
	local frame = UiTheme.Frame(parent, UDim2.fromOffset(size.X, size.Y), position, nil, name)
	frame.AnchorPoint = anchor
	frame.BackgroundTransparency = 1
	local scale = UiTheme.New("UIScale", { Name = "ViewScale" }, frame)
	scaled[scale] = kind
	return frame
end

local function gloss(parent: GuiObject, radius: UDim)
	local sheen = UiTheme.Frame(parent, UDim2.new(1, -6, 0.42, 0), UDim2.fromOffset(3, 2), WHITE, "Gloss")
	sheen.BackgroundTransparency = 0.93
	UiTheme.Corner(sheen, radius)
end

local function panel(parent: Instance, name: string, size: UDim2, position: UDim2?, color: Color3, radius: UDim): Frame
	local frame = UiTheme.Frame(parent, size, position, color, name)
	frame.Active = true
	UiTheme.Corner(frame, radius)
	UiTheme.Stroke(frame, BLACK, 2, 0.35)
	UiTheme.Gradient(frame, WHITE, PANEL_SHADE)
	return frame
end

local function shadow(parent: Instance, size: UDim2, position: UDim2, radius: UDim)
	local frame = UiTheme.Frame(parent, size, position + UDim2.fromOffset(0, 4), BLACK, "Shadow")
	frame.BackgroundTransparency = 0.6
	frame.ZIndex = 0
	UiTheme.Corner(frame, radius)
end

local function textStroke(label: TextLabel, thickness: number, transparency: number): UIStroke
	local stroke = UiTheme.Stroke(label, BLACK, thickness, transparency)
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	return stroke
end

local function fitText(label: TextLabel, maxSize: number)
	label.TextScaled = true
	UiTheme.New("UITextSizeConstraint", { MaxTextSize = maxSize, MinTextSize = 8 }, label)
end

local function pulse(target: Instance, seconds: number, props: { [string]: any }): Tween
	local tween = TweenService:Create(
		target,
		TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		props
	)
	tween:Play()
	return tween
end

local function makeButton(parent: Instance, spec: ButtonSpec): Btn
	local button: TextButton = UiTheme.New("TextButton", {
		Name = spec.name,
		Text = "",
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Size = spec.size or UDim2.fromScale(1, 1),
		Position = spec.position or UDim2.new(),
		AnchorPoint = spec.anchor or Vector2.zero,
		BackgroundColor3 = spec.color,
	}, parent)
	UiTheme.Corner(button, BUTTON_RADIUS)
	UiTheme.Gradient(button, WHITE, BUTTON_SHADE)
	local stroke = UiTheme.Stroke(button, BLACK, 1.5, 0.45)
	gloss(button, BUTTON_RADIUS)
	local hover = UiTheme.Frame(button, UDim2.fromScale(1, 1), nil, WHITE, "Hover")
	hover.BackgroundTransparency = 1
	UiTheme.Corner(hover, BUTTON_RADIUS)
	local label = UiTheme.Label(button, {
		name = "Text",
		text = spec.text,
		textSize = spec.textSize or 18,
		font = spec.font or UiTheme.Font,
	})
	label.ZIndex = 2
	textStroke(label, 1, 0.65)
	local press = UiTheme.New("UIScale", { Name = "Press" }, button)
	local btn: Btn = { button = button, label = label, stroke = stroke, color = spec.color, enabled = true }

	button.MouseEnter:Connect(function()
		if hoverEnabled and btn.enabled then
			hover.BackgroundTransparency = HOVER_TRANSPARENCY
		end
	end)
	button.MouseLeave:Connect(function()
		hover.BackgroundTransparency = 1
		UiTheme.Tween(press, PRESS_TIME * 2, { Scale = 1 })
	end)
	button.MouseButton1Down:Connect(function()
		if btn.enabled then
			UiTheme.Tween(press, PRESS_TIME, { Scale = PRESS_SCALE })
		end
	end)
	button.MouseButton1Up:Connect(function()
		UiTheme.Tween(press, PRESS_TIME * 2, { Scale = 1 })
	end)
	return btn
end

local function setEnabled(btn: Btn, enabled: boolean, color: Color3?)
	btn.enabled = enabled
	btn.button.BackgroundColor3 = if enabled then color or btn.color else DISABLED_COLOR
	btn.label.TextTransparency = if enabled then 0 else DISABLED_TEXT
end

local function onClick(btn: Btn, callback: () -> ())
	btn.button.Activated:Connect(function()
		if btn.enabled then
			callback()
		end
	end)
end

local function releaseAll()
	local current = handlers
	for _, key in holding do
		if current then
			current.hold(key, 0)
		end
	end
	table.clear(holding)
end

local function holdButton(parent: Instance, spec: ButtonSpec, key: string, value: number): Btn
	local btn = makeButton(parent, spec)
	local button = btn.button
	local function release()
		if holding[button] == nil then
			return
		end
		holding[button] = nil
		if handlers then
			handlers.hold(key, 0)
		end
	end
	button.MouseButton1Down:Connect(function()
		local current = handlers
		if not btn.enabled or not current then
			return
		end
		holding[button] = key
		current.hold(key, value)
	end)
	button.MouseButton1Up:Connect(release)
	button.MouseLeave:Connect(release)
	button.InputEnded:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1 then
			release()
		end
	end)
	table.insert(controls, btn)
	return btn
end

local function setControlsEnabled(enabled: boolean)
	for _, btn in controls do
		setEnabled(btn, enabled)
	end
	for _, label in dimmables do
		label.TextTransparency = if enabled then 0 else 0.45
	end
	if not enabled then
		releaseAll()
	end
end

local function hasAmmo(id: string): boolean
	local weapon = WeaponConfig.Weapons[id]
	return weapon ~= nil and (weapon.ammo == nil or (lastAmmo[id] or 0) > 0)
end

local function setGridOpen(open: boolean)
	if grid then
		grid.Visible = open
	end
	if dismiss then
		dismiss.Visible = open
	end
	if weaponCaret then
		weaponCaret.Text = if open then "▾" else "▴"
	end
	if open and blurbCard then
		blurbCard.Visible = false
	end
end

local function pickWeapon(id: string)
	if handlers and WeaponConfig.Weapons[id] then
		handlers.weapon(id)
	end
	setGridOpen(false)
end

local function cycleWeapon(step: number)
	local order = WeaponConfig.Order
	local index = table.find(order, selectedWeapon) or 1
	for offset = 1, #order do
		local id = order[(index - 1 + step * offset) % #order + 1]
		if hasAmmo(id) then
			pickWeapon(id)
			return
		end
	end
end

local function buildTop(host: Frame)
	local size = Vector2.new(TOP_WIDTH, TOP_HEIGHT)
	local frame = holder(host, "Turn", size, UDim2.new(0.5, 0, 0, 6), Vector2.new(0.5, 0), "top")
	shadow(frame, UDim2.fromScale(1, 1), UDim2.new(), CELL_RADIUS)
	local card = panel(frame, "Card", UDim2.fromScale(1, 1), nil, PANEL_COLOR, CELL_RADIUS)
	gloss(card, CELL_RADIUS)

	local badge = UiTheme.Frame(card, UDim2.fromOffset(TIMER_SIZE, TIMER_SIZE), UDim2.fromOffset(6, 5), Colors.Ink)
	badge.Name = "Timer"
	UiTheme.Corner(badge, ROUND)
	UiTheme.Stroke(badge, Colors.Accent, 2, 0)
	timerPulse = UiTheme.New("UIScale", { Name = "Pulse" }, badge)
	timerText = UiTheme.Label(badge, { textSize = 20, font = UiTheme.TitleFont })
	timerBadge = badge

	local textWidth = TOP_WIDTH - WIND_WIDTH - TIMER_SIZE - 26
	whoLabel = UiTheme.Label(card, {
		name = "Who",
		size = UDim2.fromOffset(textWidth, 26),
		position = UDim2.fromOffset(TIMER_SIZE + 14, 3),
		textSize = 22,
		font = UiTheme.TitleFont,
		align = Enum.TextXAlignment.Left,
	})
	hintLabel = UiTheme.Label(card, {
		name = "Hint",
		size = UDim2.fromOffset(textWidth, 12),
		position = UDim2.fromOffset(TIMER_SIZE + 14, 28),
		textSize = 11,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	local bar = UiTheme.Bar(card, Colors.Accent, UDim2.fromOffset(textWidth, 4), UDim2.fromOffset(TIMER_SIZE + 14, 42))
	bar.label.Visible = false
	turnBar = bar

	local divider =
		UiTheme.Frame(card, UDim2.fromOffset(2, TOP_HEIGHT - 14), UDim2.new(1, -WIND_WIDTH - 4, 0, 7), BLACK)
	divider.BackgroundTransparency = 0.6
	UiTheme.Label(card, {
		text = "WIND",
		size = UDim2.fromOffset(50, 12),
		position = UDim2.new(1, -WIND_WIDTH + 4, 0, 4),
		textSize = 10,
		font = Enum.Font.GothamBlack,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	windWord = UiTheme.Label(card, {
		size = UDim2.fromOffset(60, 12),
		position = UDim2.new(1, -8, 0, 4),
		anchor = Vector2.new(1, 0),
		textSize = 10,
		font = UiTheme.BodyFont,
		align = Enum.TextXAlignment.Right,
	})
	local value = UiTheme.Label(card, {
		size = UDim2.fromOffset(WIND_WIDTH - 8, 22),
		position = UDim2.new(1, -WIND_WIDTH + 4, 0, 16),
		textSize = 20,
		font = UiTheme.TitleFont,
	})
	textStroke(value, 1, 0.6)
	windValue = value
	local gauge =
		UiTheme.Frame(card, UDim2.fromOffset(WIND_WIDTH - 16, 5), UDim2.new(1, -WIND_WIDTH + 8, 0, 41), Colors.Ink)
	UiTheme.Corner(gauge, ROUND)
	local fill = UiTheme.Frame(gauge, UDim2.fromScale(0, 1), UDim2.fromScale(0.5, 0), WHITE, "Fill")
	UiTheme.Corner(fill, ROUND)
	windFill = fill
	local tick = UiTheme.Frame(gauge, UDim2.new(0, 2, 1, 4), UDim2.new(0.5, 0, 0, -2), WHITE, "Centre")
	tick.AnchorPoint = Vector2.new(0.5, 0)
	tick.BackgroundTransparency = 0.4
end

local function buildLeave(host: Frame)
	local frame = holder(host, "Leave", LEAVE_SIZE, UDim2.new(1, -EDGE, 0, 6), Vector2.new(1, 0), "top")
	local btn = makeButton(frame, { name = "Leave", text = "✕  Leave", color = LEAVE_COLOR, textSize = 15 })
	onClick(btn, function()
		if handlers then
			handlers.leave()
		end
	end)
end

local function buildPlayerList(host: Frame)
	local rows = math.ceil(4 / CHIP_COLUMNS)
	local size = Vector2.new(CHIPS_WIDTH, rows * CHIP_SIZE.Y + (rows - 1) * CHIP_GAP)
	local frame = holder(host, "Players", size, UDim2.fromOffset(EDGE + 4, 6), Vector2.zero, "top")
	UiTheme.New("UIGridLayout", {
		CellSize = UDim2.fromOffset(CHIP_SIZE.X, CHIP_SIZE.Y),
		CellPadding = UDim2.fromOffset(CHIP_GAP, CHIP_GAP),
		FillDirectionMaxCells = CHIP_COLUMNS,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, frame)
	playerList = frame
end

local function buildCallout(host: Frame)
	local frame = holder(host, "Callout", CALLOUT_SIZE, UDim2.fromScale(0.5, 0.36), Vector2.new(0.5, 0.5), "base")
	frame.Visible = false
	local inner = UiTheme.Frame(frame, UDim2.fromScale(1, 1), nil, nil, "Inner")
	inner.BackgroundTransparency = 1
	calloutPop = UiTheme.New("UIScale", { Name = "Pop" }, inner)
	local title = UiTheme.Label(inner, {
		text = "YOUR TURN!",
		size = UDim2.new(1, 0, 0, 70),
		textSize = 58,
		font = UiTheme.TitleFont,
		color = Colors.Accent,
	})
	calloutStroke = textStroke(title, 3, 0)
	calloutTitle = title
	local sub = UiTheme.Label(inner, {
		text = "Drag from your tank to aim",
		size = UDim2.new(1, 0, 0, 24),
		position = UDim2.fromOffset(0, 72),
		textSize = 18,
	})
	textStroke(sub, 2, 0.2)
	calloutSub = sub
	callout = frame
end

local function buildSpectate(host: Frame)
	local frame = holder(host, "Spectate", SPECTATE_SIZE, UDim2.new(0.5, 0, 1, -EDGE), Vector2.new(0.5, 1), "base")
	frame.Visible = false
	local card = panel(frame, "Card", UDim2.fromScale(1, 1), nil, PANEL_COLOR, ROUND)
	spectateLabel = UiTheme.Label(card, { textSize = 15, color = Colors.Muted })
	spectate = frame
end

local function buildDismiss(host: Frame)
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
		setGridOpen(false)
	end)
	dismiss = button
end

local function cell(parent: Instance, name: string, x: number, width: number, title: string): Frame
	local frame =
		UiTheme.Frame(parent, UDim2.fromOffset(width, CELL_HEIGHT), UDim2.fromOffset(x, DOCK_PAD), CELL_COLOR, name)
	UiTheme.Corner(frame, CELL_RADIUS)
	UiTheme.Stroke(frame, CELL_STROKE, 1, 0.55)
	UiTheme.Gradient(frame, Color3.fromRGB(215, 220, 235), WHITE)
	UiTheme.Label(frame, {
		name = "Header",
		text = title,
		size = UDim2.new(1, -16, 0, HEADER_HEIGHT),
		position = UDim2.fromOffset(8, 3),
		textSize = 11,
		font = Enum.Font.GothamBlack,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	return frame
end

local function arrowSpec(name: string, text: string, left: boolean): ButtonSpec
	return {
		name = name,
		text = text,
		color = BUTTON_COLOR,
		size = UDim2.fromOffset(ARROW_WIDTH, CONTENT_HEIGHT),
		position = if left
			then UDim2.fromOffset(SIDE_INSET, CONTENT_Y)
			else UDim2.new(1, -SIDE_INSET - ARROW_WIDTH, 0, CONTENT_Y),
		textSize = 22,
	}
end

local function footBar(parent: Frame, color: Color3): UiTheme.Bar
	local size = UDim2.new(1, -SIDE_INSET * 2, 0, FOOT_HEIGHT)
	local bar = UiTheme.Bar(parent, color, size, UDim2.fromOffset(SIDE_INSET, FOOT_Y))
	bar.label.Visible = false
	return bar
end

local function buildMove(parent: Frame, x: number)
	local frame = cell(parent, "Move", x, MOVE_WIDTH, "MOVE")
	holdButton(frame, arrowSpec("Left", "◀", true), "move", -1)
	holdButton(frame, arrowSpec("Right", "▶", false), "move", 1)
	local value = UiTheme.Label(frame, {
		name = "Fuel",
		size = UDim2.new(1, -CENTER_X * 2, 0, 30),
		position = UDim2.fromOffset(CENTER_X, CONTENT_Y + 8),
		textSize = 26,
		font = UiTheme.TitleFont,
		color = FUEL_COLOR,
	})
	textStroke(value, 1, 0.6)
	fuelText = value
	local caption = UiTheme.Label(frame, {
		text = "FUEL",
		size = UDim2.new(1, -CENTER_X * 2, 0, 12),
		position = UDim2.fromOffset(CENTER_X, CONTENT_Y + 40),
		textSize = 10,
		font = Enum.Font.GothamBlack,
		color = Colors.Muted,
	})
	table.insert(dimmables, value)
	table.insert(dimmables, caption)
	fuelBar = footBar(frame, FUEL_COLOR)
end

local function buildDial(
	parent: Frame,
	x: number,
	name: string,
	key: string,
	color: Color3,
	labels: { string },
	leftStep: number
): Dial
	local frame = cell(parent, name, x, DIAL_WIDTH, string.upper(name))
	holdButton(frame, arrowSpec("Less", labels[1], true), key, leftStep)
	holdButton(frame, arrowSpec("More", labels[2], false), key, -leftStep)
	local value = UiTheme.Label(frame, {
		name = "Value",
		size = UDim2.new(1, -CENTER_X * 2, 0, 36),
		position = UDim2.fromOffset(CENTER_X, CONTENT_Y + 12),
		font = UiTheme.TitleFont,
		color = color,
	})
	fitText(value, 30)
	textStroke(value, 1, 0.6)
	table.insert(dimmables, value)
	return { value = value, bar = footBar(frame, color) }
end

local function buildGrid(parent: Frame)
	local rows = math.ceil(#WeaponConfig.Order / GRID_COLUMNS)
	local width = GRID_COLUMNS * TILE_SIZE.X + (GRID_COLUMNS - 1) * GRID_GAP + GRID_PAD * 2
	local height = GRID_TITLE + rows * TILE_SIZE.Y + (rows - 1) * GRID_GAP + GRID_PAD * 2
	local frame = panel(
		parent,
		"WeaponGrid",
		UDim2.fromOffset(width, height),
		UDim2.fromOffset(WEAPON_CENTER_X, TAB_HEIGHT - 6),
		PANEL_COLOR,
		PANEL_RADIUS
	)
	frame.AnchorPoint = Vector2.new(0.5, 1)
	frame.Visible = false
	frame.ZIndex = 10
	UiTheme.Label(frame, {
		text = "CHOOSE WEAPON",
		size = UDim2.new(1, -GRID_PAD * 2, 0, GRID_TITLE),
		position = UDim2.fromOffset(GRID_PAD, GRID_PAD - 4),
		textSize = 12,
		font = Enum.Font.GothamBlack,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	local body = UiTheme.Frame(
		frame,
		UDim2.new(1, -GRID_PAD * 2, 1, -GRID_PAD * 2 - GRID_TITLE),
		UDim2.fromOffset(GRID_PAD, GRID_PAD + GRID_TITLE),
		nil,
		"Tiles"
	)
	body.BackgroundTransparency = 1
	UiTheme.New("UIGridLayout", {
		CellSize = UDim2.fromOffset(TILE_SIZE.X, TILE_SIZE.Y),
		CellPadding = UDim2.fromOffset(GRID_GAP, GRID_GAP),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, body)
	for index, id in WeaponConfig.Order do
		local weapon = WeaponConfig.Weapons[id]
		local btn = makeButton(body, {
			name = id,
			text = weapon.name,
			color = CELL_COLOR,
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
		onClick(btn, function()
			if hasAmmo(id) then
				pickWeapon(id)
			end
		end)
		tiles[id] = { btn = btn, ammo = ammo }
	end
	grid = frame
end

local function buildBlurb(parent: Frame)
	local card = panel(
		parent,
		"Blurb",
		UDim2.fromOffset(WEAPON_WIDTH + 40, 0),
		UDim2.fromOffset(WEAPON_CENTER_X, TAB_HEIGHT - 6),
		PANEL_COLOR,
		CELL_RADIUS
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
	blurbLabel = label
	blurbCard = card
end

local function buildWeapon(parent: Frame, x: number)
	local frame = cell(parent, "Weapon", x, WEAPON_WIDTH, "WEAPON")
	local prev = makeButton(frame, arrowSpec("PrevWeapon", "◀", true))
	onClick(prev, function()
		cycleWeapon(-1)
	end)
	local nextBtn = makeButton(frame, arrowSpec("NextWeapon", "▶", false))
	onClick(nextBtn, function()
		cycleWeapon(1)
	end)

	local name = makeButton(frame, {
		name = "WeaponName",
		text = "",
		color = Colors.Ink,
		size = UDim2.new(1, -CENTER_X * 2, 0, CONTENT_HEIGHT),
		position = UDim2.fromOffset(CENTER_X, CONTENT_Y),
		font = UiTheme.TitleFont,
	})
	name.label.Size = UDim2.new(1, -24, 0, 28)
	name.label.Position = UDim2.fromOffset(12, 6)
	fitText(name.label, 22)
	onClick(name, function()
		setGridOpen(not (grid and grid.Visible))
	end)
	weaponName = name
	local stats = UiTheme.Label(name.button, {
		size = UDim2.new(1, -12, 0, 14),
		position = UDim2.fromOffset(6, 38),
		textSize = 11,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
	})
	stats.ZIndex = 2
	weaponStats = stats
	local caret = UiTheme.Label(name.button, {
		text = "▴",
		size = UDim2.fromOffset(14, 14),
		position = UDim2.new(1, -4, 0, 3),
		anchor = Vector2.new(1, 0),
		textSize = 11,
		color = Colors.Muted,
	})
	caret.ZIndex = 2
	weaponCaret = caret

	local pips = UiTheme.Frame(
		frame,
		UDim2.new(1, -CENTER_X * 2, 0, PIP_SIZE.Y),
		UDim2.fromOffset(CENTER_X, FOOT_Y),
		nil,
		"Pips"
	)
	pips.BackgroundTransparency = 1
	UiTheme.New("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 5),
	}, pips)
	for index, id in WeaponConfig.Order do
		local pip = UiTheme.Frame(pips, UDim2.fromOffset(PIP_SIZE.X, PIP_SIZE.Y), nil, Colors.Stroke, id)
		pip.LayoutOrder = index
		UiTheme.Corner(pip, ROUND)
		weaponPips[id] = pip
	end
end

local function buildFire(parent: Frame, x: number)
	local glow = UiTheme.Frame(
		parent,
		UDim2.fromOffset(FIRE_WIDTH + 10, CELL_HEIGHT + 10),
		UDim2.fromOffset(x + FIRE_WIDTH / 2, DOCK_PAD + CELL_HEIGHT / 2),
		FIRE_GLOW,
		"FireGlow"
	)
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.BackgroundTransparency = 1
	UiTheme.Corner(glow, PANEL_RADIUS)
	fireGlow = glow
	local btn = makeButton(parent, {
		name = "Fire",
		text = "FIRE!",
		color = FIRE_COLOR,
		size = UDim2.fromOffset(FIRE_WIDTH, CELL_HEIGHT),
		position = UDim2.fromOffset(x, DOCK_PAD),
		textSize = 36,
		font = UiTheme.TitleFont,
	})
	btn.button.ZIndex = 2
	textStroke(btn.label, 2, 0.35)
	if keyboard then
		btn.label.Position = UDim2.fromOffset(0, -6)
		local key = UiTheme.Label(btn.button, {
			text = "SPACE",
			size = UDim2.new(1, 0, 0, 12),
			position = UDim2.new(0, 0, 1, -20),
			textSize = 10,
			font = Enum.Font.GothamBlack,
			color = WHITE,
		})
		key.TextTransparency = 0.35
		key.ZIndex = 2
	end
	onClick(btn, function()
		if handlers then
			handlers.fire()
		end
	end)
	fireBtn = btn
end

local function buildTabs(parent: Frame)
	local tab = panel(
		parent,
		"HealthTab",
		UDim2.fromOffset(HEALTH_TAB_WIDTH, TAB_HEIGHT + TAB_OVERLAP),
		UDim2.fromOffset(18, 0),
		PANEL_COLOR,
		CELL_RADIUS
	)
	tab.ZIndex = 2
	UiTheme.Label(tab, {
		text = "♥",
		size = UDim2.fromOffset(18, TAB_HEIGHT),
		position = UDim2.fromOffset(10, 0),
		textSize = 18,
		color = HEALTH_LOW_COLOR,
	})
	local number = UiTheme.Label(tab, {
		size = UDim2.fromOffset(44, TAB_HEIGHT),
		position = UDim2.fromOffset(32, 0),
		textSize = 19,
		font = UiTheme.TitleFont,
		align = Enum.TextXAlignment.Left,
	})
	textStroke(number, 1, 0.6)
	healthText = number
	local bar = UiTheme.Bar(tab, HEALTH_COLOR, UDim2.fromOffset(HEALTH_TAB_WIDTH - 90, 10), UDim2.fromOffset(78, 8))
	bar.label.Visible = false
	healthBar = bar
	local flash = UiTheme.Frame(tab, UDim2.fromScale(1, 1), nil, HEALTH_LOW_COLOR, "Flash")
	flash.BackgroundTransparency = 1
	UiTheme.Corner(flash, CELL_RADIUS)
	healthFlash = flash

	if not keyboard then
		return
	end
	local hints = panel(
		parent,
		"KeyHints",
		UDim2.fromOffset(HINT_TAB_WIDTH, TAB_HEIGHT + TAB_OVERLAP),
		UDim2.new(1, -18, 0, 0),
		PANEL_COLOR,
		CELL_RADIUS
	)
	hints.AnchorPoint = Vector2.new(1, 0)
	hints.ZIndex = 2
	local label = UiTheme.Label(hints, {
		text = KEY_HINTS,
		size = UDim2.new(1, -16, 0, TAB_HEIGHT - 8),
		position = UDim2.fromOffset(8, 4),
		font = UiTheme.BodyFont,
		color = Colors.Muted,
	})
	fitText(label, 11)
end

local function buildDock(host: Frame)
	local frame = holder(
		host,
		"Dock",
		Vector2.new(DOCK_WIDTH, DOCK_TOTAL_HEIGHT),
		UDim2.new(0.5, 0, 1, -EDGE),
		Vector2.new(0.5, 1),
		"dock"
	)
	frame.ZIndex = 6
	dockRoot = frame
	buildTabs(frame)
	shadow(frame, UDim2.fromOffset(DOCK_WIDTH, DOCK_HEIGHT), UDim2.fromOffset(0, TAB_HEIGHT), PANEL_RADIUS)
	local body = panel(
		frame,
		"Panel",
		UDim2.fromOffset(DOCK_WIDTH, DOCK_HEIGHT),
		UDim2.fromOffset(0, TAB_HEIGHT),
		PANEL_COLOR,
		PANEL_RADIUS
	)
	body.ZIndex = 3
	gloss(body, PANEL_RADIUS)

	local x = DOCK_PAD
	buildMove(body, x)
	x += MOVE_WIDTH + CELL_GAP
	buildWeapon(body, x)
	x += WEAPON_WIDTH + CELL_GAP
	powerDial = buildDial(body, x, "Power", "power", POWER_COLOR, { "−", "+" }, -1)
	x += DIAL_WIDTH + CELL_GAP
	angleDial = buildDial(body, x, "Angle", "angle", ANGLE_COLOR, { "◀", "▶" }, 1)
	x += DIAL_WIDTH + CELL_GAP
	buildFire(body, x)

	buildGrid(frame)
	buildBlurb(frame)
end

local function showBlurb(id: string)
	local card, label = blurbCard, blurbLabel
	local weapon = WeaponConfig.Weapons[id]
	if not card or not label or not weapon or (grid and grid.Visible) then
		return
	end
	blurbToken += 1
	local token = blurbToken
	label.Text = `<b>{weapon.name}</b>  {weapon.blurb}`
	card.Visible = true
	task.delay(BLURB_SECONDS, function()
		if blurbToken == token then
			card.Visible = false
		end
	end)
end

local function playCallout()
	local frame, pop, title, stroke, sub = callout, calloutPop, calloutTitle, calloutStroke, calloutSub
	if not frame or not pop or not title or not stroke or not sub then
		return
	end
	calloutToken += 1
	local token = calloutToken
	frame.Visible = true
	pop.Scale = 0.4
	title.TextTransparency, stroke.Transparency, sub.TextTransparency = 1, 1, 1
	UiTheme.Tween(pop, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
	UiTheme.Tween(title, 0.2, { TextTransparency = 0 })
	UiTheme.Tween(stroke, 0.2, { Transparency = 0 })
	UiTheme.Tween(sub, 0.3, { TextTransparency = 0 })
	task.delay(CALLOUT_SECONDS, function()
		if calloutToken ~= token then
			return
		end
		UiTheme.Tween(pop, 0.3, { Scale = 1.15 })
		UiTheme.Tween(title, 0.3, { TextTransparency = 1 })
		UiTheme.Tween(stroke, 0.3, { Transparency = 1 })
		UiTheme.Tween(sub, 0.3, { TextTransparency = 1 })
		task.delay(0.3, function()
			if calloutToken == token then
				frame.Visible = false
			end
		end)
	end)
end

local function hideCallout()
	calloutToken += 1
	if callout then
		callout.Visible = false
	end
end

local function setUrgent(urgent: boolean)
	if timerTween then
		timerTween:Cancel()
		timerTween = nil
	end
	local badge, scale = timerBadge, timerPulse
	if not badge or not scale then
		return
	end
	scale.Scale = 1
	badge.BackgroundColor3 = if urgent then HEALTH_LOW_COLOR else Colors.Ink
	local stroke = badge:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = if urgent then WHITE else Colors.Accent
	end
	if turnBar then
		turnBar.fill.BackgroundColor3 = if urgent then HEALTH_LOW_COLOR else Colors.Accent
	end
	if urgent then
		timerTween = pulse(scale, 0.35, { Scale = 1.14 })
	end
end

local function setFireGlow(on: boolean)
	if fireTween then
		fireTween:Cancel()
		fireTween = nil
	end
	local glow = fireGlow
	if not glow then
		return
	end
	glow.BackgroundTransparency = if on then 0.8 else 1
	glow.Size = UDim2.fromOffset(FIRE_WIDTH + 10, CELL_HEIGHT + 10)
	if on then
		fireTween = pulse(glow, 0.7, {
			BackgroundTransparency = 0.35,
			Size = UDim2.fromOffset(FIRE_WIDTH + 18, CELL_HEIGHT + 16),
		})
	end
end

local function healthColor(fraction: number): Color3
	if fraction <= HEALTH_LOW then
		return HEALTH_LOW_COLOR
	end
	return if fraction <= HEALTH_WARN then HEALTH_WARN_COLOR else HEALTH_COLOR
end

local function ammoText(weapon: WeaponConfig.Weapon, ammo: number): string
	if weapon.ammo == nil then
		return "∞"
	end
	return if ammo > 0 then `x{ammo}` else "EMPTY"
end

local function ammoChanged(ammo: { [string]: number }): boolean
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

local function paintWeapons(view: View)
	local ammoDirty = ammoChanged(view.ammo)
	if not changed("weapon", view.weaponId) and not ammoDirty then
		return
	end
	selectedWeapon = view.weaponId
	local weapon = WeaponConfig.Weapons[view.weaponId]
	if not weapon then
		return
	end
	local available = hasAmmo(weapon.id)
	if weaponName then
		setText(weaponName.label, weapon.name)
		weaponName.label.TextColor3 = if available then Colors.Text else Colors.Bad
	end
	if weaponStats then
		local ammo = ammoText(weapon, lastAmmo[weapon.id] or 0)
		weaponStats.Text = `{ammo}  ·  DMG {weapon.damage}  ·  BLAST {weapon.radius}`
		weaponStats.TextColor3 = if available then Colors.Muted else Colors.Bad
	end
	for id, pip in weaponPips do
		local selected = id == view.weaponId
		pip.BackgroundColor3 = if selected then Colors.Accent else Colors.Stroke
		pip.BackgroundTransparency = if selected or hasAmmo(id) then 0 else 0.65
	end
	for id, tile in tiles do
		local option = WeaponConfig.Weapons[id]
		local selected = id == view.weaponId
		local stocked = hasAmmo(id)
		tile.ammo.Text = ammoText(option, lastAmmo[id] or 0)
		tile.ammo.TextColor3 = if stocked then Colors.Accent else Colors.Bad
		setEnabled(tile.btn, stocked, if selected then Colors.PanelLight else CELL_COLOR)
		tile.btn.stroke.Color = if selected then Colors.Accent else BLACK
		tile.btn.stroke.Thickness = if selected then 2.5 else 1.5
		tile.btn.stroke.Transparency = if selected then 0 else 0.45
	end
	if weapon.id ~= shownWeapon then
		shownWeapon = weapon.id
		showBlurb(weapon.id)
	end
end

local function paintFire(view: View)
	local btn = fireBtn
	if not btn then
		return
	end
	local ready = view.canFire and hasAmmo(view.weaponId)
	local state = if ready then "FIRE!" elseif view.canFire then "EMPTY" else "WAIT"
	if not changed("fire", state) then
		return
	end
	btn.label.Text = state
	setEnabled(btn, ready)
	setFireGlow(ready)
end

local function buildChip(parent: Frame, row: TankRow, order: number): Chip
	local size = UDim2.fromOffset(CHIP_SIZE.X, CHIP_SIZE.Y)
	local frame = panel(parent, `Chip_{row.userId}`, size, nil, PANEL_COLOR, CELL_RADIUS)
	frame.LayoutOrder = order
	local stroke = frame:FindFirstChildOfClass("UIStroke") :: UIStroke
	local marker = UiTheme.Frame(frame, UDim2.fromOffset(22, 22), UDim2.fromOffset(7, 8), row.color, "Marker")
	UiTheme.Corner(marker, if row.team > 0 then UDim.new(0, 6) else ROUND)
	UiTheme.Stroke(marker, BLACK, 1.5, 0.4)
	local team = UiTheme.Label(marker, {
		text = if row.team > 0 then tostring(row.team) else "",
		textSize = 13,
		font = UiTheme.TitleFont,
	})
	textStroke(team, 1, 0.5)
	local name = UiTheme.Label(frame, {
		text = row.name,
		size = UDim2.new(1, -42, 0, 18),
		position = UDim2.fromOffset(35, 3),
		textSize = 13,
		align = Enum.TextXAlignment.Left,
	})
	local bar = UiTheme.Bar(frame, HEALTH_COLOR, UDim2.new(1, -44, 0, 7), UDim2.fromOffset(35, 24))
	bar.label.Visible = false
	return {
		root = frame,
		name = name,
		bar = bar,
		marker = marker,
		stroke = stroke,
		health = -1,
		alive = true,
		active = false,
		me = false,
		painted = false,
	}
end

local function chipsMatch(rows: { TankRow }): boolean
	if #rows ~= #chipKeys then
		return false
	end
	for index, row in rows do
		local key = chipKeys[index]
		if key.userId ~= row.userId or key.team ~= row.team or key.name ~= row.name then
			return false
		end
	end
	return true
end

local function syncChips(rows: { TankRow })
	local list = playerList
	if not list or chipsMatch(rows) then
		return
	end
	for _, chip in chips do
		chip.root:Destroy()
	end
	table.clear(chips)
	table.clear(chipKeys)
	for order, row in rows do
		chips[row.userId] = buildChip(list, row, order)
		table.insert(chipKeys, { userId = row.userId, team = row.team, name = row.name })
	end
end

local function paintChips(rows: { TankRow }, meUserId: number)
	for _, row in rows do
		local chip = chips[row.userId]
		if not chip then
			continue
		end
		local active = row.alive and row.userId == activeUserId
		local me = row.userId == meUserId
		local same = chip.health == row.health and chip.alive == row.alive and chip.active == active and chip.me == me
		if chip.painted and same then
			continue
		end
		chip.painted, chip.health, chip.alive, chip.active, chip.me = true, row.health, row.alive, active, me
		local fraction = math.clamp(row.health / math.max(1, row.maxHealth), 0, 1)
		chip.bar.fill.BackgroundColor3 = healthColor(fraction)
		UiTheme.SetBar(chip.bar, if row.alive then fraction else 0)
		chip.name.Text = if row.alive then row.name else `✖ {row.name}`
		chip.name.TextColor3 = if me then Colors.Accent else Colors.Text
		chip.name.TextTransparency = if row.alive then 0 else 0.5
		chip.root.BackgroundTransparency = if row.alive then 0 else 0.5
		chip.root.BackgroundColor3 = if active then Colors.PanelLight else PANEL_COLOR
		chip.marker.BackgroundTransparency = if row.alive then 0 else 0.6
		chip.stroke.Color = if active then Colors.Accent else BLACK
		chip.stroke.Thickness = if active then 2.5 else 2
		chip.stroke.Transparency = if active then 0 else 0.35
	end
end

local function resolveActive(view: View, who: string): number?
	if view.myTurn then
		return view.meUserId
	end
	local name = string.match(who, "^(.+)'s turn$")
	if not name then
		return nil
	end
	for _, row in view.rows do
		if row.name == name then
			return row.userId
		end
	end
	return nil
end

local function paintTurn(view: View)
	local who, seconds = string.match(view.banner, "^(.-) · (%d+)s$")
	local title = who or view.banner
	local count = if seconds then tonumber(seconds) else nil
	if changed("who", title) or changed("myTurnWho", view.myTurn) then
		activeUserId = resolveActive(view, title)
		if whoLabel then
			whoLabel.Text = title
		end
	end
	if whoLabel and changed("whoColor", view.myTurn) then
		whoLabel.TextColor3 = if view.myTurn then Colors.Accent else Colors.Text
	end
	if changed("hasTimer", count ~= nil) then
		local shift = if count then TIMER_SIZE + 14 else 12
		if timerBadge then
			timerBadge.Visible = count ~= nil
		end
		for _, item: GuiObject? in { whoLabel :: GuiObject?, hintLabel, turnBar and turnBar.root } do
			if item then
				item.Position = UDim2.fromOffset(shift, item.Position.Y.Offset)
			end
		end
	end
	if timerText and count then
		setText(timerText, tostring(count))
	end
	if hintLabel and changed("hint", view.myTurn) then
		hintLabel.Text = if not view.myTurn
			then ""
			elseif keyboard then "Drag from your tank to aim  ·  Space to fire"
			else "Drag from your tank to aim"
	end
	local bar = turnBar
	if bar then
		local step = math.floor(math.clamp(view.turnFraction, 0, 1) * TURN_BAR_STEPS + 0.5)
		if changed("turnStep", step) then
			UiTheme.SetBar(bar, step / TURN_BAR_STEPS)
			bar.root.Visible = step > 0
		end
	end
	local urgent = count ~= nil and (count <= URGENT_SECONDS or view.turnFraction < URGENT_FRACTION)
	if changed("urgent", urgent) then
		setUrgent(urgent)
	end
	if changed("myTurn", view.myTurn) then
		if view.myTurn and view.alive then
			playCallout()
		else
			hideCallout()
		end
	end
end

local function paintWind(wind: number)
	local value, word, fill = windValue, windWord, windFill
	if not value or not word or not fill then
		return
	end
	local strength = math.floor(math.abs(wind) + 0.5)
	local signed = if wind < 0 then -strength else strength
	if not changed("wind", signed) then
		return
	end
	local step = WIND_STEPS[1]
	for _, candidate in WIND_STEPS do
		if strength >= candidate.at then
			step = candidate
		end
	end
	word.Text = step.word
	word.TextColor3 = step.color
	value.TextColor3 = step.color
	fill.BackgroundColor3 = step.color
	local reach = math.clamp(strength / ArenaConfig.WindMax, 0, 1) * 0.5
	fill.AnchorPoint = Vector2.new(if signed < 0 then 1 else 0, 0)
	fill.Size = UDim2.fromScale(reach, 1)
	if strength == 0 then
		value.Text = "0"
		return
	end
	local arrows = math.clamp(math.ceil(strength / ArenaConfig.WindMax * WIND_ARROWS), 1, WIND_ARROWS)
	local glyphs = string.rep(if signed > 0 then "▶" else "◀", arrows)
	value.Text = if signed > 0 then `{strength} {glyphs}` else `{glyphs} {strength}`
end

local function paintDial(dial: Dial?, key: string, value: number, low: number, high: number, suffix: string)
	if not dial then
		return
	end
	local rounded = math.floor(value + 0.5)
	if not changed(key, rounded) then
		return
	end
	dial.value.Text = `{rounded}{suffix}`
	UiTheme.SetBar(dial.bar, (value - low) / math.max(1, high - low))
end

local function paintVitals(view: View)
	local health = math.ceil(view.health)
	local previous = cache.health
	if changed("health", health) then
		local fraction = view.health / math.max(1, view.maxHealth)
		if healthBar then
			healthBar.fill.BackgroundColor3 = healthColor(fraction)
			UiTheme.SetBar(healthBar, fraction)
		end
		if healthText then
			healthText.Text = tostring(health)
			healthText.TextColor3 = healthColor(fraction)
		end
		if healthFlash and type(previous) == "number" and health < previous then
			healthFlash.BackgroundTransparency = 0.35
			UiTheme.Tween(healthFlash, 0.6, { BackgroundTransparency = 1 })
		end
	end
	local fuel = math.ceil(view.fuel)
	if changed("fuel", fuel) then
		if fuelText then
			fuelText.Text = tostring(fuel)
		end
		if fuelBar then
			UiTheme.SetBar(fuelBar, view.fuel / math.max(1, view.maxFuel))
		end
	end
end

local function paintPresence(view: View)
	local playing = view.participant and view.alive
	local state = if playing then "play" elseif view.participant then "dead" else "watch"
	if not changed("presence", state) then
		return
	end
	if dockRoot then
		dockRoot.Visible = playing
	end
	if not playing then
		setGridOpen(false)
		releaseAll()
	end
	if spectate and spectateLabel then
		spectate.Visible = not playing
		spectateLabel.Text = if view.participant then "Your tank was destroyed  ·  spectating" else "Spectating"
	end
end

-- Pixels of the screen bottom the dock covers, so the arena camera can keep the ground floor above it.
function ArenaHudController:GetBottomInset(): number
	local host, frame = root, dockRoot
	if not host or not frame or not host.Visible or not frame.Visible then
		return 0
	end
	return math.max(0, host.AbsolutePosition.Y + host.AbsoluteSize.Y - frame.AbsolutePosition.Y)
end

function ArenaHudController:SetHandlers(value: Handlers)
	handlers = value
end

function ArenaHudController:SetVisible(visible: boolean)
	local host = root
	if not host or host.Visible == visible then
		return
	end
	host.Visible = visible
	if visible then
		return
	end
	table.clear(cache)
	table.clear(holding)
	table.clear(lastAmmo)
	table.clear(chipKeys)
	for _, chip in chips do
		chip.root:Destroy()
	end
	table.clear(chips)
	shownWeapon = ""
	activeUserId = nil
	setGridOpen(false)
	setUrgent(false)
	setFireGlow(false)
	hideCallout()
end

function ArenaHudController:Update(view: View)
	local host = root
	if not host or not host.Visible then
		return
	end
	paintTurn(view)
	paintWind(view.wind)
	syncChips(view.rows)
	paintChips(view.rows, view.meUserId)
	paintPresence(view)
	if changed("controls", view.myTurn and view.alive) then
		setControlsEnabled(view.myTurn and view.alive)
	end
	paintVitals(view)
	paintDial(powerDial, "power", view.power, TankConfig.PowerMin, TankConfig.PowerMax, "")
	paintDial(angleDial, "angle", view.angle, TankConfig.AngleMin, TankConfig.AngleMax, "°")
	paintWeapons(view)
	paintFire(view)
end

function ArenaHudController:Init() end

function ArenaHudController:Start()
	keyboard = UserInputService.KeyboardEnabled
	hoverEnabled = UserInputService.MouseEnabled
	local gui = janitor:Add(UiTheme.Screen("ArenaHud", DISPLAY_ORDER, false), "Destroy") :: ScreenGui
	local host = UiTheme.Frame(gui, UDim2.fromScale(1, 1), nil, nil, "Root")
	host.BackgroundTransparency = 1
	host.Visible = false
	root = host

	buildTop(host)
	buildLeave(host)
	buildPlayerList(host)
	buildCallout(host)
	buildSpectate(host)
	buildDismiss(host)
	buildDock(host)

	janitor:Add(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera), "Disconnect")
	watchCamera()
end

return ArenaHudController
