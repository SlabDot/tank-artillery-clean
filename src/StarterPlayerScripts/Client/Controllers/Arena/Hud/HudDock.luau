--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudFx = require(script.Parent.HudFx)
local HudState = require(script.Parent.HudState)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)
local HudWeapons = require(script.Parent.HudWeapons)
local HudWidgets = require(script.Parent.HudWidgets)

-- The designer's name contains a slash, so it can't go through HudWidgets.Find.
local FUEL_GAUGE = "ProgressBar/barbkg"

local Palette = HudStyle.Palette
local Motion = HudStyle.Motion
local changed = HudState.Changed

local HudDock = {}

local ui: {
	health: HudTypes.Meter?,
	armor: HudTypes.Meter?,
	fuelLeft: UIGradient?,
	fuelRight: UIGradient?,
	fuelLevel: NumberValue?,
	fuelText: TextLabel?,
	powerText: TextLabel?,
	angleText: TextLabel?,
	fireButton: ImageButton?,
	fireText: TextLabel?,
	firePulse: UIScale?,
	fireTween: Tween?,
} = {}
local fireReady = false

local function arcMask(gauge: Instance, half: string): UIGradient?
	local arc = HudWidgets.Find(gauge, `{half}/Arc`)
	return arc and arc:FindFirstChildOfClass("UIGradient")
end

-- Each half of the drained arc is masked by a hard-edged gradient pivoting on the gauge centre: Rotation
-- (level - 180) keeps the side clockwise of the level, so the dark covers from the fuel level to the F end.
local function setFuelArc(fraction: number)
	local left, right = ui.fuelLeft, ui.fuelRight
	if not left or not right then
		return
	end
	local arc = HudStyle.FuelArc
	local level = arc.From + (arc.To - arc.From) * math.clamp(fraction, 0, 1)
	left.Rotation = math.min(level, 0) - 180
	right.Rotation = math.max(level, 0) - 180
end

local function bindFuel(battle: Instance)
	ui.fuelText = HudWidgets.Find(battle, "fuel_number")
	local gauge = battle:FindFirstChild(FUEL_GAUGE)
	if not gauge then
		warn(`[ArenaHudController] MatchHud is missing the fuel gauge {FUEL_GAUGE}`)
		return
	end
	ui.fuelLeft = arcMask(gauge, "DrainLeft")
	ui.fuelRight = arcMask(gauge, "DrainRight")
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
	local value = HudWidgets.Find(panel, "number_background/number_Text")
	if value then
		table.insert(HudState.dimmables, value)
	end
	return value
end

local function bindFire(battle: Instance)
	local button = HudWidgets.Find(battle, "fire_button_background/fire_button")
	if not button then
		return
	end
	ui.fireButton = button
	ui.fireText = HudWidgets.Find(button, "button_text")
	ui.firePulse = Instance.new("UIScale")
	ui.firePulse.Parent = button
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		local current = HudState.handlers
		if fireReady and current then
			HudFx.Punch(button, Motion.FirePunch)
			current.fire()
		end
	end)
end

local function bindLeave(battle: Instance)
	local button = HudWidgets.Find(battle, "close")
	if not button then
		return
	end
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		local current = HudState.handlers
		if current then
			current.leave()
		end
	end)
end

function HudDock.Bind(battle: Instance)
	HudState.dockRoot = battle :: GuiObject
	ui.health = HudWidgets.Meter(HudWidgets.Find(battle, "health_bar"), HudWidgets.Find(battle, "health_number"))
	ui.armor = HudWidgets.Meter(HudWidgets.Find(battle, "armor_bar"), HudWidgets.Find(battle, "armor_number"))
	bindFuel(battle)
	ui.powerText = bindDial(HudWidgets.Find(battle, "power_background"), "power", -1)
	ui.angleText = bindDial(HudWidgets.Find(battle, "angle_background"), "angle", 1)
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

local function paintMeter(meter: HudTypes.Meter?, key: string, value: number, maxValue: number)
	if not meter then
		return
	end
	local shown = math.max(0, math.ceil(value))
	local previous = HudState.cache[key]
	if not changed(key, shown) and not changed(`{key}Max`, maxValue) then
		return
	end
	HudWidgets.SetFill(meter.mask, if maxValue > 0 then value / maxValue else 0)
	local cap = math.ceil(maxValue)
	HudFx.CountTo(meter.value, shown, function(current: number): string
		return `{current}/{cap}`
	end)
	if type(previous) == "number" and shown < previous then
		HudFx.Flash(meter.value, Palette.HealthLow)
		-- The bar sits in a UIListLayout, which owns its Position, so the layout's frame is what shakes.
		local container = HudState.dockRoot and HudState.dockRoot.Parent
		if container and container:IsA("GuiObject") then
			HudFx.Shake(container, Motion.HitShake)
		end
	end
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
	end
end

function HudDock.PaintDials(view: HudTypes.View)
	local power, angle = math.floor(view.power + 0.5), math.floor(view.angle + 0.5)
	if ui.powerText and changed("power", power) then
		ui.powerText.Text = tostring(power)
	end
	if ui.angleText and changed("angle", angle) then
		ui.angleText.Text = tostring(angle)
	end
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
	pulse.Scale = 1
	if on then
		ui.fireTween = HudWidgets.Pulse(pulse, 0.7, { Scale = HudStyle.Timing.FireReadyScale })
	end
end

function HudDock.PaintFire(view: HudTypes.View)
	local ready = view.canFire and HudWeapons.HasAmmo(view.weaponId)
	local state = if ready then "FIRE" elseif view.canFire then "EMPTY" else "WAIT"
	if not changed("fire", state) then
		return
	end
	fireReady = ready
	if ui.fireText then
		ui.fireText.Text = state
	end
	if ui.fireButton then
		ui.fireButton.ImageColor3 = if ready then Palette.White else Palette.DimImage
	end
	setFirePulse(ready)
end

function HudDock.Reset()
	fireReady = false
	setFirePulse(false)
end

return HudDock
