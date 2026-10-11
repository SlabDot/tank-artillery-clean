--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudConfirm = require(script.Parent.HudConfirm)
local HudFx = require(script.Parent.HudFx)
local HudState = require(script.Parent.HudState)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)
local HudWeapons = require(script.Parent.HudWeapons)
local HudWidgets = require(script.Parent.HudWidgets)

local FUEL_GAUGE = "fuel_gauge"
local DIAL_PANELS = { "power_panel", "angle_panel" }
-- Touch has no A/D keys: these drive the tank while held, and show with the touch dials.
local DRIVE_BUTTONS: { [string]: number } = { drive_left = -1, drive_right = 1 }
local DIAL_LIMITS = {
	power = { min = TankConfig.PowerMin, max = TankConfig.PowerMax },
	angle = { min = TankConfig.AngleMin, max = TankConfig.AngleMax },
}
-- The two masks meet at the top of the arc; the right one turns this far past centre once it should be fully
-- grey, so no sliver of red shows along the seam.
local FUEL_SEAM_DEGREES = 2

local Palette = HudStyle.Palette
local Motion = HudStyle.Motion
local Timing = HudStyle.Timing
local Fuel = HudStyle.Fuel
local Vitals = HudStyle.Vitals
local Dials = HudStyle.Dials
local changed = HudState.Changed

local LOCKED_IN = "LOCKED IN"

local HudDock = {}

local ui: {
	health: HudTypes.Meter?,
	armor: HudTypes.Meter?,
	fuelLeft: UIGradient?,
	fuelRight: UIGradient?,
	fuelLevel: NumberValue?,
	fuelText: TextLabel?,
	fuelTextColor: Color3?,
	fuelGauge: GuiObject?,
	fuelPulse: NumberValue?,
	fuelTween: Tween?,
	powerText: TextLabel?,
	angleText: TextLabel?,
	dials: { GuiObject },
	fireButton: ImageButton?,
	fireText: TextLabel?,
	fireTextColor: Color3?,
	fireTextSize: UDim2?,
	fireHover: NumberValue?,
	firePress: NumberValue?,
	firePulse: NumberValue?,
	fireTween: Tween?,
} = { dials = {} }
local fireReady = false
local chipTokens: { [UIGradient]: number } = {}
local lowTweens: { [string]: Tween } = {}
local lockedIn = false

local function arcMask(gauge: Instance, half: string): UIGradient?
	local arc = HudWidgets.Find(gauge, `{half}/arc`)
	return arc and arc:FindFirstChildOfClass("UIGradient")
end

-- Each half of the used-up (grey) arc is masked by a hard-edged gradient pivoting on the gauge centre: Rotation
-- (level - 180) keeps the side clockwise of the level, so the dark covers from the fuel level to the F end.
local function setFuelArc(fraction: number)
	local left, right = ui.fuelLeft, ui.fuelRight
	if not left or not right then
		return
	end
	local arc = HudStyle.FuelArc
	local level = arc.From + (arc.To - arc.From) * math.clamp(fraction, 0, 1)
	left.Rotation = math.min(level, 0) - 180
	right.Rotation = math.max(level, -FUEL_SEAM_DEGREES) - 180
end

local function bindFuel(battle: Instance)
	ui.fuelText = HudWidgets.Find(battle, "fuel_number")
	ui.fuelTextColor = ui.fuelText and ui.fuelText.TextColor3
	local gauge = HudWidgets.Find(battle, FUEL_GAUGE)
	if not gauge then
		warn(`[ArenaHudController] MatchHud is missing the fuel gauge {FUEL_GAUGE}`)
		return
	end
	ui.fuelGauge = gauge
	ui.fuelPulse = HudFx.Factor(gauge, "LowFuel")
	ui.fuelLeft = arcMask(gauge, "empty_left")
	ui.fuelRight = arcMask(gauge, "empty_right")
	local level = Instance.new("NumberValue")
	level.Value = 1
	level.Changed:Connect(setFuelArc)
	ui.fuelLevel = level
	setFuelArc(1)
end

local function bindDial(panel: Instance?, key: string, leftStep: number): TextLabel?
	if not panel then
		return nil
	end
	HudWidgets.BindHold(HudWidgets.Find(panel, "left_button"), key, leftStep)
	HudWidgets.BindHold(HudWidgets.Find(panel, "right_button"), key, -leftStep)
	if panel:IsA("GuiObject") then
		table.insert(ui.dials, panel)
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
			return
		end
		-- Further clicks are ignored until the next paint, which locks the button once the shot is sent.
		fireReady = false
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

-- The POWER and ANGLE panels are touch controls; with a mouse and keyboard the aim readout by the tank is enough.
-- Following the last input keeps a touch laptop right whichever way it is being used.
local function showDials(touch: boolean)
	for _, panel in ui.dials do
		panel.Visible = touch
	end
end

local function bindTouchDials()
	showDials(UserInputService.TouchEnabled and not UserInputService.MouseEnabled)
	UserInputService.LastInputTypeChanged:Connect(function(kind: Enum.UserInputType)
		if kind == Enum.UserInputType.Touch then
			showDials(true)
		elseif kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Keyboard then
			showDials(false)
		end
	end)
end

function HudDock.Bind(battle: Instance)
	HudState.dockRoot = battle :: GuiObject
	ui.health = bindMeter(battle, "health")
	ui.armor = bindMeter(battle, "armor")
	bindFuel(battle)
	ui.powerText = bindDial(HudWidgets.Find(battle, DIAL_PANELS[1]), "power", -1)
	ui.angleText = bindDial(HudWidgets.Find(battle, DIAL_PANELS[2]), "angle", 1)
	for name, direction in DRIVE_BUTTONS do
		local button = HudWidgets.Find(battle, name)
		if button and button:IsA("GuiButton") then
			HudWidgets.BindHold(button, "move", direction)
			table.insert(ui.dials, button)
		end
	end
	bindTouchDials()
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
	if not changed(key, shown) and not changed(`{key}Max`, maxValue) then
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

-- The number turns yellow below half a tank and red when low, and the gauge throbs while fuel is nearly gone.
local function paintFuelWarning(fraction: number)
	local low = fraction <= Fuel.Low
	local text = ui.fuelText
	if text then
		local color = if low then Palette.HealthLow elseif fraction <= Fuel.Warn then Fuel.WarnColor else ui.fuelTextColor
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
