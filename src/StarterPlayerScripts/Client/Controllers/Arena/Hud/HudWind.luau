--!strict

local RunService = game:GetService("RunService")

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local HudState = require("./HudState")
local HudStyle = require("./HudStyle")
local HudTypes = require("./HudTypes")
local HudWidgets = require("./HudWidgets")

local WIND = HudStyle.Wind

local HudWind = {}

type Strip = { ImageLabel }

local ui: {
	gauge: GuiObject?,
	valueText: TextLabel?,
	punch: UIScale?,
	chevrons: Strip,
} = { chevrons = {} }

local lit: Strip = {}
local litColor = Color3.new(1, 1, 1)
local blowingLeft = false
local flowConnection: RBXScriptConnection? = nil

local function stripOf(gauge: Instance): Strip
	local strip = {}
	for index = 1, WIND.Chevrons do
		local chevron = HudWidgets.Find(gauge, `chevrons/chevron_{index}`)
		if chevron then
			table.insert(strip, chevron)
		end
	end
	return strip
end

local function colorFor(strength: number): Color3
	local color = WIND.Colors[1].color
	for _, step in WIND.Colors do
		if strength >= step.from then
			color = step.color
		end
	end
	return color
end

local function dim(strip: Strip)
	for _, chevron in strip do
		chevron.ImageTransparency = WIND.DimTransparency
		chevron.ImageColor3 = WIND.Colors[1].color
	end
end

-- A light runs along the lit chevrons in the wind's direction, so the gauge reads as moving air.
local function flow()
	local count = #lit
	if count == 0 then
		return
	end
	local phase = (os.clock() / WIND.FlowSeconds) % 1 * count
	for index, chevron in lit do
		local along = if blowingLeft then count + 1 - index else index
		local distance = math.abs(phase - (along - 0.5))
		local glow = math.clamp(1 - distance, 0, 1)
		chevron.ImageColor3 = litColor:Lerp(Color3.new(1, 1, 1), glow * 0.6)
		chevron.ImageTransparency = WIND.FlowDim * (1 - glow)
	end
end

-- The plate is 9-sliced so it can be wide without stretching its stone edges; the slices are drawn at the plate's
-- height over the art's (its `ArtHeight` attribute), so the edges keep their thickness on every screen.
local function keepSlice(plate: ImageLabel)
	local artHeight = plate:GetAttribute("ArtHeight")
	if type(artHeight) ~= "number" or artHeight <= 0 then
		return
	end
	local function fit()
		plate.SliceScale = plate.AbsoluteSize.Y / artHeight
	end
	plate:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
end

function HudWind.Bind(gauge: Instance?)
	if not gauge then
		return
	end
	if gauge:IsA("ImageLabel") and gauge.ScaleType == Enum.ScaleType.Slice then
		keepSlice(gauge)
	end
	ui.gauge = if gauge:IsA("GuiObject") then gauge else nil
	ui.valueText = HudWidgets.Find(gauge, "value_box/value_text")
	ui.chevrons = stripOf(gauge)
	local box = HudWidgets.Find(gauge, "value_box")
	if box then
		ui.punch = UiTheme.New("UIScale", { Name = "Punch" }, box)
	end
	dim(ui.chevrons)
	if not flowConnection then
		flowConnection = RunService.RenderStepped:Connect(flow)
	end
end

function HudWind.Paint(view: HudTypes.View)
	if not HudState.Changed("wind", view.wind) then
		return
	end
	local wind = view.wind
	-- A calm match (every new player's, ArenaConfig.WindMinLevel) only ever read WIND 0: the gauge shows once there is
	-- wind to read.
	if ui.gauge then
		ui.gauge.Visible = wind ~= 0
	end
	if ui.valueText then
		HudWidgets.SetText(ui.valueText, tostring(math.abs(wind)))
	end
	local strength = math.min(1, math.abs(wind) / ArenaConfig.WindMax)
	local count = if wind == 0 then 0 else math.clamp(math.ceil(strength * WIND.Chevrons), 1, WIND.Chevrons)
	blowingLeft = wind < 0
	dim(ui.chevrons)
	for _, chevron in ui.chevrons do
		chevron.Rotation = if blowingLeft then 180 else 0
	end
	lit = table.move(ui.chevrons, 1, count, 1, {})
	litColor = colorFor(strength)
	local punch = ui.punch
	if punch then
		punch.Scale = WIND.Punch
		UiTheme.Tween(punch, WIND.PunchSeconds, { Scale = 1 }, Enum.EasingStyle.Back)
	end
end

function HudWind.Reset()
	table.clear(lit)
	dim(ui.chevrons)
end

return HudWind
