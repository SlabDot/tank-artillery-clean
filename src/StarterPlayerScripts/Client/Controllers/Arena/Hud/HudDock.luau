--!strict

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local HudFx = require("./HudFx")
local HudState = require("./HudState")
local HudStyle = require("./HudStyle")
local HudTypes = require("./HudTypes")
local HudWeapons = require("./HudWeapons")
local HudWidgets = require("./HudWidgets")
local InputMode = require("../../Core/System/InputMode")

local FUEL_BAR = "fuel_bar"
-- Width of the soft step at the fill's edge, as a share of the bar.
local FUEL_EDGE = 0.002
local DIAL_PANELS = { "power_panel", "angle_panel" }
-- Touch has no A/D keys: these drive the tank while held, and show with the touch dials.
local DRIVE_BUTTONS: { [string]: number } = { drive_left = -1, drive_right = 1 }
-- The A / D label in each drive arrow's corner, shown on mouse and keyboard only (a pad gets the left-stick glyph on
-- the fuel bar, touch gets neither).
local KEY_HINT = "key_hint"
local DIAL_LIMITS = {
	power = { min = TankConfig.PowerMin, max = TankConfig.PowerMax },
	angle = { min = TankConfig.AngleMin, max = TankConfig.AngleMax },
}

local Palette = HudStyle.Palette
local Motion = HudStyle.Motion
local Timing = HudStyle.Timing
local Fuel = HudStyle.Fuel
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
	fuelCut: UIGradient?,
	fuelLevel: NumberValue?,
	fuelText: TextLabel?,
	fuelTextColor: Color3?,
	fuelGauge: GuiObject?,
	fuelPulse: NumberValue?,
	fuelTween: Tween?,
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

-- The drive arrows show on every input (a mouse player drives on them or A/D alike). The POWER and ANGLE dials
-- stay hidden: the drag is the one way to aim, and the guide's readout under the tank shows the numbers.
local function bindDriveButtons()
	for _, button in ui.driveButtons do
		button.Visible = true
	end
	for _, panel in ui.dialPanels do
		panel.Visible = false
	end
end

function HudDock.Bind(battle: Instance)
	HudState.dockRoot = battle :: GuiObject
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
	local hints: { GuiObject } = {}
	for _, button in ui.driveButtons do
		local hint = button:FindFirstChild(KEY_HINT)
		if hint and hint:IsA("GuiObject") then
			table.insert(hints, hint)
		end
	end
	local function paintKeyHints()
		for _, hint in hints do
			hint.Visible = InputMode.Get() == "Keyboard"
		end
	end
	InputMode.Changed:Connect(paintKeyHints)
	paintKeyHints()
	bindFire(battle)
	-- Stickers are opened by StickerController, so the sticker button only gets hover here.
	local hud = battle:FindFirstAncestor("HUD_1")
	local stickers = hud and hud:FindFirstChild("icon_button", true)
	if stickers and stickers:IsA("GuiButton") then
		HudFx.Hover(stickers)
	end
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
	HudWeapons.BindButtons(HudWidgets.Find(battle, "weapon_button"))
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

-- Health shows on the top card and the tank's tag; the dock only shakes when the player's tank is hit.
function HudDock.PaintVitals(view: HudTypes.View)
	local health = math.max(0, math.ceil(view.health))
	local previous = HudState.cache.health
	if changed("health", health) and type(previous) == "number" and health < previous then
		-- The dock sits in a UIListLayout, which owns its Position, so the layout's frame is what shakes.
		local container = HudState.dockRoot and HudState.dockRoot.Parent
		if container and container:IsA("GuiObject") then
			HudFx.Shake(container, Motion.HitShake)
		end
	end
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
end

return HudDock
