--!strict

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local HudConfirm = require("./HudConfirm")
local HudFx = require("./HudFx")
local HudState = require("./HudState")
local HudStyle = require("./HudStyle")
local HudTypes = require("./HudTypes")
local HudWeapons = require("./HudWeapons")
local HudWidgets = require("./HudWidgets")
local InputMode = require("../../Core/System/InputMode")

local FUEL_BAR = "fuel_bar"
-- Without touch the drive arrows are hidden, so the fuel bar moves down into their slot in the dock (authored on the
-- bar as this attribute); with touch it sits above the dock where it was authored.
local FUEL_DESK_ATTRIBUTE = "DeskPosition"
-- Width of the soft step at the fill's edge, as a share of the bar.
local FUEL_EDGE = 0.002
local DIAL_PANELS = { "power_panel", "angle_panel" }
-- Touch has no A/D keys: these drive the tank while held, and show with the touch dials.
local DRIVE_BUTTONS: { [string]: number } = { drive_left = -1, drive_right = 1 }
local DIAL_LIMITS = {
	power = { min = TankConfig.PowerMin, max = TankConfig.PowerMax },
	angle = { min = TankConfig.AngleMin, max = TankConfig.AngleMax },
}

local Palette = HudStyle.Palette
local Motion = HudStyle.Motion
local Timing = HudStyle.Timing
local Fuel = HudStyle.Fuel
local Vitals = HudStyle.Vitals
local Dials = HudStyle.Dials
local changed = HudState.Changed

local LOCKED_IN = "LOCKED IN"
-- What a click on a greyed-out FIRE button says, by the button's state.
local REFUSED_TEXT: { [string]: string } = {
	EMPTY = "Out of ammo - pick another weapon",
	WAIT = "Wait for your turn to fire",
	[LOCKED_IN] = "Your shot is in - wait for your next turn",
}
local REFUSED_GAP_SECONDS = 1.5

local HudDock = {}

local ui: {
	health: HudTypes.Meter?,
	armor: HudTypes.Meter?,
	fuelCut: UIGradient?,
	fuelLevel: NumberValue?,
	fuelText: TextLabel?,
	fuelTextColor: Color3?,
	fuelGauge: GuiObject?,
	fuelPulse: NumberValue?,
	fuelTween: Tween?,
	fuelHome: UDim2?,
	powerText: TextLabel?,
	angleText: TextLabel?,
	driveButtons: { GuiObject },
	dialPanels: { GuiObject },
	fireButton: ImageButton?,
	fireText: TextLabel?,
	fireTextColor: Color3?,
	fireTextSize: UDim2?,
	fireHover: NumberValue?,
	firePress: NumberValue?,
	firePulse: NumberValue?,
	fireTween: Tween?,
} = { driveButtons = {}, dialPanels = {} }
local fireReady = false
local fireState = ""
local refusedAt = -math.huge
local chipTokens: { [UIGradient]: number } = {}
local lowTweens: { [string]: Tween } = {}
local lockedIn = false

-- The fill's `level` gradient is fully see-through past the fuel level, so the bar drains from the right without
-- squashing its art.
local function setFuelLevel(fraction: number)
	local cut = ui.fuelCut
	if not cut then
		return
	end
	local level = math.clamp(fraction, 0, 1)
	local edge = math.clamp(level, FUEL_EDGE, 1 - FUEL_EDGE)
	cut.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, if level <= 0 then 1 else 0),
		NumberSequenceKeypoint.new(edge - FUEL_EDGE, if level <= 0 then 1 else 0),
		NumberSequenceKeypoint.new(edge, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
end

local function bindFuel(battle: Instance)
	local bar = HudWidgets.Find(battle, FUEL_BAR)
	if not bar then
		return
	end
	local text = HudWidgets.Find(bar, "fuel_number")
	ui.fuelText = text
	ui.fuelTextColor = text and text.TextColor3
	local shadow = bar:FindFirstChild("fuel_number_shadow")
	if text and shadow and shadow:IsA("TextLabel") then
		text:GetPropertyChangedSignal("Text"):Connect(function()
			shadow.Text = text.Text
		end)
	end
	ui.fuelGauge = bar
	ui.fuelHome = bar.Position
	ui.fuelPulse = HudFx.Factor(bar, "LowFuel")
	local fill = HudWidgets.Find(bar, "fill/level")
	ui.fuelCut = if fill and fill:IsA("UIGradient") then fill else nil
	local level = Instance.new("NumberValue")
	level.Value = 1
	level.Changed:Connect(setFuelLevel)
	ui.fuelLevel = level
	setFuelLevel(1)
end

local function bindDial(panel: Instance?, key: string, leftStep: number): TextLabel?
	if not panel then
		return nil
	end
	HudWidgets.BindHold(HudWidgets.Find(panel, "left_button"), key, leftStep)
	HudWidgets.BindHold(HudWidgets.Find(panel, "right_button"), key, -leftStep)
	if panel:IsA("GuiObject") then
		panel.Visible = true
	end
	local value = HudWidgets.Find(panel, "value_box/value_text")
	if value then
		table.insert(HudState.dimmables, value)
	end
	return value
end

local function settleFire(hovered: boolean, pressed: boolean)
	local hover, press = ui.fireHover, ui.firePress
	if hover then
		UiTheme.Tween(hover, Motion.HoverSeconds, { Value = if hovered then Motion.HoverScale else 1 })
	end
	if press then
		UiTheme.Tween(press, Timing.PressTime, { Value = if pressed then Timing.PressScale else 1 })
	end
end

local function refused()
	local text = REFUSED_TEXT[fireState]
	local notifications = Loader.NotificationController
	if not text or not notifications or os.clock() - refusedAt < REFUSED_GAP_SECONDS then
		return
	end
	refusedAt = os.clock()
	notifications:Show(text, "warn")
end

-- Hover and press only animate while a shot can actually go, so clicks on a locked or waiting button do nothing.
local function bindFire(battle: Instance)
	local button = HudWidgets.Find(battle, "fire_plate/fire_button")
	if not button then
		return
	end
	ui.fireButton = button
	ui.fireText = HudWidgets.Find(button, "fire_text")
	ui.fireTextColor = ui.fireText and ui.fireText.TextColor3
	ui.fireTextSize = ui.fireText and ui.fireText.Size
	ui.firePulse = HudFx.Factor(button, "ReadyPulse")
	ui.fireHover = HudFx.Factor(button, "Hover")
	ui.firePress = HudFx.Factor(button, "Press")
	local hovered = false
	button.MouseEnter:Connect(function()
		hovered = true
		settleFire(fireReady, false)
	end)
	button.MouseLeave:Connect(function()
		hovered = false
		settleFire(false, false)
	end)
	button.MouseButton1Down:Connect(function()
		settleFire(fireReady and hovered, fireReady)
	end)
	button.MouseButton1Up:Connect(function()
		settleFire(fireReady and hovered, false)
	end)
	button.Activated:Connect(function()
		local current = HudState.handlers
		if not fireReady or not current then
			if not fireReady then
				refused()
			end
			return
		end
		-- Further clicks are ignored until the next paint, which locks the button once the shot is sent. A click that
		-- sends nothing (the tutorial holding fire) keeps the label at FIRE, so the paint must not skip it as unchanged.
		fireReady = false
		HudState.cache.fire = nil
		settleFire(false, false)
		HudFx.Punch(button, Motion.FirePunch)
		current.fire()
	end)
end

local function bindLeave(battle: Instance)
	local button = HudWidgets.Find(battle, "close")
	if not button then
		return
	end
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		HudConfirm.Open(function()
			local current = HudState.handlers
			if current then
				current.leave()
			end
		end)
	end)
end

local function bindMeter(battle: Instance, name: string): HudTypes.Meter?
	local meter = HudWidgets.Meter(
		HudWidgets.Find(battle, `{name}_fill`),
		HudWidgets.Find(battle, `{name}_number`),
		HudWidgets.Find(battle, `{name}_chip`)
	)
	-- HudFx.Flash returns to this colour; recording it now keeps a low-health red from becoming the rest colour.
	if meter then
		meter.value:SetAttribute("FxColor", meter.value.TextColor3)
	end
	return meter
end

-- The drive arrows and the POWER and ANGLE panels are touch controls; a mouse and keyboard or a gamepad has its own,
-- and the aim guide's readout shows the power and angle. Following the preferred input keeps a touch laptop right
-- whichever way it is being used.
local function showDriveButtons(touch: boolean)
	for _, button in ui.driveButtons do
		button.Visible = touch
	end
	for _, panel in ui.dialPanels do
		panel.Visible = touch
	end
	local fuel, home = ui.fuelGauge, ui.fuelHome
	local desk = if fuel then fuel:GetAttribute(FUEL_DESK_ATTRIBUTE) else nil
	if fuel and home then
		fuel.Position = if not touch and typeof(desk) == "UDim2" then desk else home
	end
end

local function bindDriveButtons()
	showDriveButtons(InputMode.IsTouch())
	InputMode.Changed:Connect(function(mode: InputMode.Mode)
		showDriveButtons(mode == "Touch")
	end)
end

function HudDock.Bind(battle: Instance)
	HudState.dockRoot = battle :: GuiObject
	ui.health = bindMeter(battle, "health")
	ui.armor = bindMeter(battle, "armor")
	bindFuel(battle)
	ui.powerText = bindDial(HudWidgets.Find(battle, DIAL_PANELS[1]), "power", -1)
	ui.angleText = bindDial(HudWidgets.Find(battle, DIAL_PANELS[2]), "angle", 1)
	for _, name in DIAL_PANELS do
		local panel = HudWidgets.Find(battle, name)
		if panel and panel:IsA("GuiObject") then
			table.insert(ui.dialPanels, panel)
		end
	end
	for name, direction in DRIVE_BUTTONS do
		local button = HudWidgets.Find(battle, name)
		if button and button:IsA("GuiButton") then
			HudWidgets.BindHold(button, "move", direction)
			table.insert(ui.driveButtons, button)
		end
	end
	bindDriveButtons()
	bindFire(battle)
	bindLeave(battle)
	-- Stickers are opened by StickerController, so the sticker button only gets hover here.
	local stickers = battle:FindFirstChild("icon_button")
	if stickers and stickers:IsA("GuiButton") then
		HudFx.Hover(stickers)
	end
	local hud = battle:FindFirstAncestor("HUD_1")
	local settings = hud and hud:FindFirstChild("settings_button", true)
	if settings and settings:IsA("GuiButton") then
		HudFx.Hover(settings)
		settings.Activated:Connect(function()
			local controller = Loader.SettingsController
			if controller then
				controller:Open()
			end
		end)
	end
	HudWeapons.BindButtons(HudWidgets.Find(battle, "weapon_button"), HudWidgets.Find(battle, "inventory_button"))
end

-- The chip is a red copy of the bar under the fill: after a hit it holds the old value for a beat, so the
-- chunk that was lost shows, then drains down to the fill. Any other change keeps it level with the fill.
local function paintChip(chip: UIGradient?, fraction: number, hurt: boolean)
	if not chip then
		return
	end
	local token = (chipTokens[chip] or 0) + 1
	chipTokens[chip] = token
	if not hurt then
		HudWidgets.SetFill(chip, fraction)
		return
	end
	task.delay(Vitals.ChipDelay, function()
		if chipTokens[chip] == token then
			UiTheme.Tween(chip, Vitals.ChipSeconds, { Offset = Vector2.new(fraction - HudStyle.MaskEdge, 0) })
		end
	end)
end

-- Health below Vitals.Low keeps its number red and throbbing until it is healed.
local function setLowPulse(meter: HudTypes.Meter, key: string, on: boolean)
	local running: Tween? = lowTweens[key]
	if (running ~= nil) == on then
		return
	end
	local pulse = HudFx.Factor(meter.value, "LowHealth")
	if running then
		running:Cancel()
		lowTweens[key] = nil
		UiTheme.Tween(pulse, Vitals.PulseSeconds, { Value = 1 })
		return
	end
	pulse.Value = 1
	lowTweens[key] = HudWidgets.Pulse(pulse, Vitals.PulseSeconds, { Value = Vitals.PulseScale })
end

local function paintMeter(meter: HudTypes.Meter?, key: string, value: number, maxValue: number)
	if not meter then
		return
	end
	local shown = math.max(0, math.ceil(value))
	local previous = HudState.cache[key]
	local valueChanged = changed(key, shown)
	local maxChanged = changed(`{key}Max`, maxValue)
	if not valueChanged and not maxChanged then
		return
	end
	local fraction = if maxValue > 0 then math.clamp(value / maxValue, 0, 1) else 0
	local hurt = type(previous) == "number" and shown < previous
	local healed = type(previous) == "number" and shown > previous
	HudWidgets.SetFill(meter.mask, fraction)
	paintChip(meter.chip, fraction, hurt)
	local cap = math.ceil(maxValue)
	HudFx.CountTo(meter.value, shown, function(current: number): string
		return `{current}/{cap}`
	end)
	local low = key == "health" and fraction <= Vitals.Low and shown > 0
	local rest = if low then Palette.HealthLow else nil
	setLowPulse(meter, key, low)
	if healed then
		HudFx.Flash(meter.value, Vitals.HealColor, rest)
	elseif not hurt then
		local authored = meter.value:GetAttribute("FxColor")
		meter.value.TextColor3 = rest or (if typeof(authored) == "Color3" then authored else meter.value.TextColor3)
	end
	if hurt then
		HudFx.Flash(meter.value, Palette.HealthLow, rest)
		-- The bar sits in a UIListLayout, which owns its Position, so the layout's frame is what shakes.
		local container = HudState.dockRoot and HudState.dockRoot.Parent
		if container and container:IsA("GuiObject") then
			HudFx.Shake(container, Motion.HitShake)
		end
	end
end

local function setLowFuelPulse(on: boolean)
	local pulse = ui.fuelPulse
	if not pulse or (ui.fuelTween ~= nil) == on then
		return
	end
	if ui.fuelTween then
		ui.fuelTween:Cancel()
		ui.fuelTween = nil
	end
	if on then
		pulse.Value = 1
		ui.fuelTween = HudWidgets.Pulse(pulse, Fuel.PulseSeconds, { Value = Fuel.PulseScale })
	else
		UiTheme.Tween(pulse, Fuel.PulseSeconds, { Value = 1 })
	end
end

-- The number turns red when fuel is low, and the bar throbs while it is nearly gone.
local function paintFuelWarning(fraction: number)
	local low = fraction <= Fuel.Low
	local text = ui.fuelText
	if text then
		local color = if low then Palette.HealthLow else ui.fuelTextColor
		UiTheme.Tween(text, Timing.FillSeconds, { TextColor3 = color or Palette.White })
	end
	setLowFuelPulse(low and fraction > 0)
end

function HudDock.PaintVitals(view: HudTypes.View)
	paintMeter(ui.health, "health", view.health, view.maxHealth)
	paintMeter(ui.armor, "armor", view.armor or 0, view.maxArmor or 0)
	local fuel = math.ceil(view.fuel)
	if changed("fuel", fuel) then
		if ui.fuelText then
			HudFx.CountTo(ui.fuelText, fuel, tostring)
		end
		if ui.fuelLevel then
			UiTheme.Tween(ui.fuelLevel, HudStyle.Timing.FillSeconds, { Value = view.fuel / math.max(1, view.maxFuel) })
		end
		paintFuelWarning(view.fuel / math.max(1, view.maxFuel))
	end
end

-- Each change pops the number; reaching the end of the range shakes its box and flashes it red.
local function paintDial(label: TextLabel?, key: string, value: number)
	if not label then
		return
	end
	local previous = HudState.cache[key]
	if not changed(key, value) then
		return
	end
	label.Text = tostring(value)
	if type(previous) ~= "number" then
		return
	end
	local limits = DIAL_LIMITS[key]
	if value == limits.min or value == limits.max then
		HudFx.Flash(label, Palette.HealthLow)
		local box = label.Parent
		if box and box:IsA("GuiObject") then
			HudFx.Wiggle(box, Dials.LimitWiggle)
		end
	else
		HudFx.Punch(label, Dials.Punch)
	end
end

function HudDock.PaintDials(view: HudTypes.View)
	paintDial(ui.powerText, "power", math.floor(view.power + 0.5))
	paintDial(ui.angleText, "angle", math.floor(view.angle + 0.5))
end

local function setFirePulse(on: boolean)
	if ui.fireTween then
		ui.fireTween:Cancel()
		ui.fireTween = nil
	end
	local pulse = ui.firePulse
	if not pulse then
		return
	end
	if on then
		pulse.Value = 1
		ui.fireTween = HudWidgets.Pulse(pulse, Timing.FirePulseSeconds, { Value = Timing.FireReadyScale })
	else
		UiTheme.Tween(pulse, Timing.FireFadeSeconds, { Value = 1 })
	end
end

function HudDock.PaintFire(view: HudTypes.View)
	local ready = view.canFire and HudWeapons.HasAmmo(view.weaponId)
	-- canFire drops as soon as the shot is sent, so a live tank on its own turn that cannot fire has shot already.
	-- The lock then holds through the other turns until this tank may fire again, so the button does not flicker.
	local justShot = not view.canFire and view.myTurn and view.alive
	if view.canFire or not view.alive then
		lockedIn = false
	elseif justShot then
		lockedIn = true
	end
	local idle = not view.canFire
	local state = if ready then "FIRE" elseif view.canFire then "EMPTY" elseif lockedIn then LOCKED_IN else "WAIT"
	if not changed("fire", state) then
		return
	end
	fireReady = ready
	fireState = state
	local text = ui.fireText
	if text then
		text.Text = state
		-- The grey states have the whole plate to themselves, so their longer words get a bigger box.
		text.Size = if idle then Timing.FireIdleTextSize else ui.fireTextSize or text.Size
		UiTheme.Tween(text, Timing.FireFadeSeconds, {
			TextColor3 = if idle then Palette.LockedText else ui.fireTextColor or Palette.White,
		})
	end
	local button = ui.fireButton
	if button then
		-- Hiding the red art leaves the grey stone plate behind it, so a button that cannot fire reads as greyed out.
		UiTheme.Tween(button, Timing.FireFadeSeconds, {
			ImageTransparency = if idle then 1 else 0,
			ImageColor3 = if view.canFire and not ready then Palette.DimImage else Palette.White,
		})
		if state == LOCKED_IN then
			HudFx.Punch(button, Motion.LockPunch)
		end
	end
	if not ready then
		settleFire(false, false)
	end
	setFirePulse(ready)
end

function HudDock.Reset()
	fireReady = false
	fireState = ""
	lockedIn = false
	setFirePulse(false)
	setLowFuelPulse(false)
	for key, tween in lowTweens do
		tween:Cancel()
		lowTweens[key] = nil
	end
	table.clear(chipTokens)
end

return HudDock
