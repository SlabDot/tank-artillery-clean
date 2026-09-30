--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudScale = require(script.Parent.HudScale)
local HudState = require(script.Parent.HudState)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)
local HudWeapons = require(script.Parent.HudWeapons)
local HudWidgets = require(script.Parent.HudWidgets)

local Colors = UiTheme.Colors
local Palette = HudStyle.Palette
local Radius = HudStyle.Radius
local Dock = HudStyle.Dock
local changed = HudState.Changed

local HudDock = {}

local ui: {
	healthText: TextLabel?,
	healthBar: UiTheme.Bar?,
	healthFlash: Frame?,
	fuelText: TextLabel?,
	fuelBar: UiTheme.Bar?,
	powerDial: HudTypes.Dial?,
	angleDial: HudTypes.Dial?,
	fireBtn: HudTypes.Btn?,
	fireGlow: Frame?,
	fireTween: Tween?,
} = {}

local function buildMove(parent: Frame, x: number)
	local frame = HudWidgets.Cell(parent, "Move", x, Dock.MoveWidth, "MOVE")
	HudWidgets.HoldButton(frame, HudWidgets.ArrowSpec("Left", "◀", true), "move", -1)
	HudWidgets.HoldButton(frame, HudWidgets.ArrowSpec("Right", "▶", false), "move", 1)
	local value = UiTheme.Label(frame, {
		name = "Fuel",
		size = UDim2.new(1, -Dock.CenterX * 2, 0, 30),
		position = UDim2.fromOffset(Dock.CenterX, Dock.ContentY + 8),
		textSize = 26,
		font = UiTheme.TitleFont,
		color = Palette.Fuel,
	})
	HudWidgets.TextStroke(value, 1, 0.6)
	ui.fuelText = value
	local caption = UiTheme.Label(frame, {
		text = "FUEL",
		size = UDim2.new(1, -Dock.CenterX * 2, 0, 12),
		position = UDim2.fromOffset(Dock.CenterX, Dock.ContentY + 40),
		textSize = 10,
		font = Enum.Font.GothamBlack,
		color = Colors.Muted,
	})
	table.insert(HudState.dimmables, value)
	table.insert(HudState.dimmables, caption)
	ui.fuelBar = HudWidgets.FootBar(frame, Palette.Fuel)
end

local function buildDial(
	parent: Frame,
	x: number,
	name: string,
	key: string,
	color: Color3,
	labels: { string },
	leftStep: number
): HudTypes.Dial
	local frame = HudWidgets.Cell(parent, name, x, Dock.DialWidth, string.upper(name))
	HudWidgets.HoldButton(frame, HudWidgets.ArrowSpec("Less", labels[1], true), key, leftStep)
	HudWidgets.HoldButton(frame, HudWidgets.ArrowSpec("More", labels[2], false), key, -leftStep)
	local value = UiTheme.Label(frame, {
		name = "Value",
		size = UDim2.new(1, -Dock.CenterX * 2, 0, 36),
		position = UDim2.fromOffset(Dock.CenterX, Dock.ContentY + 12),
		font = UiTheme.TitleFont,
		color = color,
	})
	HudWidgets.FitText(value, 30)
	HudWidgets.TextStroke(value, 1, 0.6)
	table.insert(HudState.dimmables, value)
	return { value = value, bar = HudWidgets.FootBar(frame, color) }
end

local function buildFire(parent: Frame, x: number)
	local glow = UiTheme.Frame(
		parent,
		UDim2.fromOffset(Dock.FireWidth + 10, Dock.CellHeight + 10),
		UDim2.fromOffset(x + Dock.FireWidth / 2, Dock.Pad + Dock.CellHeight / 2),
		Palette.FireGlow,
		"FireGlow"
	)
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.BackgroundTransparency = 1
	UiTheme.Corner(glow, Radius.Panel)
	ui.fireGlow = glow
	local btn = HudWidgets.MakeButton(parent, {
		name = "Fire",
		text = "FIRE!",
		color = Palette.Fire,
		size = UDim2.fromOffset(Dock.FireWidth, Dock.CellHeight),
		position = UDim2.fromOffset(x, Dock.Pad),
		textSize = 36,
		font = UiTheme.TitleFont,
	})
	btn.button.ZIndex = 2
	HudWidgets.TextStroke(btn.label, 2, 0.35)
	if HudState.keyboard then
		btn.label.Position = UDim2.fromOffset(0, -6)
		local key = UiTheme.Label(btn.button, {
			text = "SPACE",
			size = UDim2.new(1, 0, 0, 12),
			position = UDim2.new(0, 0, 1, -20),
			textSize = 10,
			font = Enum.Font.GothamBlack,
			color = Palette.White,
		})
		key.TextTransparency = 0.35
		key.ZIndex = 2
	end
	HudWidgets.OnClick(btn, function()
		local current = HudState.handlers
		if current then
			current.fire()
		end
	end)
	ui.fireBtn = btn
end

local function buildHealthTab(parent: Frame)
	local tab = HudWidgets.Panel(
		parent,
		"HealthTab",
		UDim2.fromOffset(Dock.HealthTabWidth, Dock.TabHeight + Dock.TabOverlap),
		UDim2.fromOffset(18, 0),
		Palette.Panel,
		Radius.Cell
	)
	tab.ZIndex = 2
	UiTheme.Label(tab, {
		text = "♥",
		size = UDim2.fromOffset(18, Dock.TabHeight),
		position = UDim2.fromOffset(10, 0),
		textSize = 18,
		color = Palette.HealthLow,
	})
	local number = UiTheme.Label(tab, {
		size = UDim2.fromOffset(44, Dock.TabHeight),
		position = UDim2.fromOffset(32, 0),
		textSize = 19,
		font = UiTheme.TitleFont,
		align = Enum.TextXAlignment.Left,
	})
	HudWidgets.TextStroke(number, 1, 0.6)
	ui.healthText = number
	local barSize = UDim2.fromOffset(Dock.HealthTabWidth - 90, 10)
	local bar = UiTheme.Bar(tab, Palette.Health, barSize, UDim2.fromOffset(78, 8))
	bar.label.Visible = false
	ui.healthBar = bar
	local flash = UiTheme.Frame(tab, UDim2.fromScale(1, 1), nil, Palette.HealthLow, "Flash")
	flash.BackgroundTransparency = 1
	UiTheme.Corner(flash, Radius.Cell)
	ui.healthFlash = flash
end

local function buildKeyHints(parent: Frame)
	local hints = HudWidgets.Panel(
		parent,
		"KeyHints",
		UDim2.fromOffset(Dock.HintTabWidth, Dock.TabHeight + Dock.TabOverlap),
		UDim2.new(1, -18, 0, 0),
		Palette.Panel,
		Radius.Cell
	)
	hints.AnchorPoint = Vector2.new(1, 0)
	hints.ZIndex = 2
	local label = UiTheme.Label(hints, {
		text = HudStyle.KeyHints,
		size = UDim2.new(1, -16, 0, Dock.TabHeight - 8),
		position = UDim2.fromOffset(8, 4),
		font = UiTheme.BodyFont,
		color = Colors.Muted,
	})
	HudWidgets.FitText(label, 11)
end

function HudDock.Build(host: Frame)
	local frame = HudScale.Holder(
		host,
		"Dock",
		Vector2.new(Dock.Width, Dock.TotalHeight),
		UDim2.new(0.5, 0, 1, -HudStyle.Edge),
		Vector2.new(0.5, 1),
		"dock"
	)
	frame.ZIndex = 6
	HudState.dockRoot = frame
	buildHealthTab(frame)
	if HudState.keyboard then
		buildKeyHints(frame)
	end
	local panelSize = UDim2.fromOffset(Dock.Width, Dock.Height)
	local panelPosition = UDim2.fromOffset(0, Dock.TabHeight)
	HudWidgets.Shadow(frame, panelSize, panelPosition, Radius.Panel)
	local body = HudWidgets.Panel(frame, "Panel", panelSize, panelPosition, Palette.Panel, Radius.Panel)
	body.ZIndex = 3
	HudWidgets.Gloss(body, Radius.Panel)

	local x = Dock.Pad
	buildMove(body, x)
	x += Dock.MoveWidth + Dock.CellGap
	HudWeapons.BuildCell(body, x)
	x += Dock.WeaponWidth + Dock.CellGap
	ui.powerDial = buildDial(body, x, "Power", "power", Palette.Power, { "−", "+" }, -1)
	x += Dock.DialWidth + Dock.CellGap
	ui.angleDial = buildDial(body, x, "Angle", "angle", Palette.Angle, { "◀", "▶" }, 1)
	x += Dock.DialWidth + Dock.CellGap
	buildFire(body, x)

	HudWeapons.BuildGrid(frame)
	HudWeapons.BuildBlurb(frame)
end

local function setFireGlow(on: boolean)
	if ui.fireTween then
		ui.fireTween:Cancel()
		ui.fireTween = nil
	end
	local glow = ui.fireGlow
	if not glow then
		return
	end
	glow.BackgroundTransparency = if on then 0.8 else 1
	glow.Size = UDim2.fromOffset(Dock.FireWidth + 10, Dock.CellHeight + 10)
	if on then
		ui.fireTween = HudWidgets.Pulse(glow, 0.7, {
			BackgroundTransparency = 0.35,
			Size = UDim2.fromOffset(Dock.FireWidth + 18, Dock.CellHeight + 16),
		})
	end
end

local function paintDial(dial: HudTypes.Dial?, key: string, value: number, low: number, high: number, suffix: string)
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

function HudDock.PaintVitals(view: HudTypes.View)
	local health = math.ceil(view.health)
	local previous = HudState.cache.health
	if changed("health", health) then
		local fraction = view.health / math.max(1, view.maxHealth)
		local color = HudWidgets.HealthColor(fraction)
		if ui.healthBar then
			ui.healthBar.fill.BackgroundColor3 = color
			UiTheme.SetBar(ui.healthBar, fraction)
		end
		if ui.healthText then
			ui.healthText.Text = tostring(health)
			ui.healthText.TextColor3 = color
		end
		local flash = ui.healthFlash
		if flash and type(previous) == "number" and health < previous then
			flash.BackgroundTransparency = 0.35
			UiTheme.Tween(flash, 0.6, { BackgroundTransparency = 1 })
		end
	end
	local fuel = math.ceil(view.fuel)
	if changed("fuel", fuel) then
		if ui.fuelText then
			ui.fuelText.Text = tostring(fuel)
		end
		if ui.fuelBar then
			UiTheme.SetBar(ui.fuelBar, view.fuel / math.max(1, view.maxFuel))
		end
	end
end

function HudDock.PaintDials(view: HudTypes.View)
	paintDial(ui.powerDial, "power", view.power, TankConfig.PowerMin, TankConfig.PowerMax, "")
	paintDial(ui.angleDial, "angle", view.angle, TankConfig.AngleMin, TankConfig.AngleMax, "°")
end

function HudDock.PaintFire(view: HudTypes.View)
	local btn = ui.fireBtn
	if not btn then
		return
	end
	local ready = view.canFire and HudWeapons.HasAmmo(view.weaponId)
	local state = if ready then "FIRE!" elseif view.canFire then "EMPTY" else "WAIT"
	if not changed("fire", state) then
		return
	end
	btn.label.Text = state
	HudWidgets.SetEnabled(btn, ready)
	setFireGlow(ready)
end

function HudDock.Reset()
	setFireGlow(false)
end

return HudDock
