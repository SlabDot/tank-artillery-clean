--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Ballistics)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local ArenaContext = require(script.Parent:WaitForChild("ArenaContext"))

local AIM_DOTS = 10
local AIM_DOT_SECONDS = 0.05
local AIM_DOT_SIZE = 0.7
local AIM_RING_SCREEN = 0.2
local AIM_KNOB_SIZE = 26
local AIM_LINE_WIDTH = 5
local AIM_IDLE_TRANSPARENCY = 0.55
local AIM_LOW_COLOR = Color3.fromRGB(255, 226, 120)
local AIM_HIGH_COLOR = Color3.fromRGB(240, 80, 60)

type Ring = {
	root: Frame,
	circle: Frame,
	stroke: UIStroke,
	line: Frame,
	knob: Frame,
	readout: TextLabel,
	shown: boolean,
}

local AimGuide = {}

local dots: { Part } = {}
local dotShown: { boolean } = {}
local ring: Ring? = nil

local function round(frame: GuiObject)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = frame
end

local function buildRing(screen: ScreenGui): Ring
	local root = Instance.new("Frame")
	root.Name = "AimRing"
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.BackgroundTransparency = 1
	root.Visible = false
	root.Parent = screen

	local circle = Instance.new("Frame")
	circle.Name = "Circle"
	circle.Size = UDim2.fromScale(1, 1)
	circle.BackgroundColor3 = Color3.new(1, 1, 1)
	circle.BackgroundTransparency = 0.9
	circle.Parent = root
	round(circle)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Thickness = 2
	stroke.Parent = circle

	local line = Instance.new("Frame")
	line.Name = "Line"
	line.AnchorPoint = Vector2.new(0.5, 0.5)
	line.BorderSizePixel = 0
	line.Parent = root
	round(line)

	local knob = Instance.new("Frame")
	knob.Name = "Knob"
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Size = UDim2.fromOffset(AIM_KNOB_SIZE, AIM_KNOB_SIZE)
	knob.Parent = root
	round(knob)
	local knobStroke = Instance.new("UIStroke")
	knobStroke.Color = Color3.new(0, 0, 0)
	knobStroke.Thickness = 2
	knobStroke.Transparency = 0.3
	knobStroke.Parent = knob

	local readout = Instance.new("TextLabel")
	readout.Name = "Readout"
	readout.AnchorPoint = Vector2.new(0.5, 1)
	readout.BackgroundTransparency = 1
	readout.Size = UDim2.fromOffset(140, 24)
	readout.Font = Enum.Font.GothamBlack
	readout.TextSize = 18
	readout.TextColor3 = Color3.new(1, 1, 1)
	readout.TextStrokeTransparency = 0.4
	readout.Parent = root

	return { root = root, circle = circle, stroke = stroke, line = line, knob = knob, readout = readout, shown = false }
end

local function pivotOnScreen(): (Vector2?, number)
	local camera = Workspace.CurrentCamera
	local mine = ArenaContext.MyTank()
	if not camera or not mine then
		return nil, 0
	end
	local top = ArenaContext.WorldPosition(mine.displayX, mine.displayY + TankConfig.BodySize.Y)
	local point = camera:WorldToViewportPoint(top)
	return Vector2.new(point.X, point.Y), camera.ViewportSize.Y * AIM_RING_SCREEN
end

local function hideDot(index: number, dot: Part)
	if dotShown[index] then
		dotShown[index] = false
		dot.Transparency = 1
	end
end

-- Shows only the first moments of flight and ignores wind, so reading the wind is still the player's job.
local function updateDots()
	local mine = ArenaContext.MyTank()
	local visible = ArenaContext.CanAim()
	local angle, power = ArenaContext.angle, ArenaContext.power
	local weapon = WeaponConfig.Weapons[ArenaContext.weaponId]
	local speed = power * ArenaConfig.SpeedPerPower * (if weapon then weapon.speedMul else 1)
	local radians = math.rad(angle)
	local vx, vy = math.cos(radians) * speed, math.sin(radians) * speed
	local startX, startY = 0, 0
	if mine then
		startX, startY = Ballistics.Muzzle(mine.x, mine.y + TankConfig.BodySize.Y, angle)
	end
	for index, dot in dots do
		local t = index * AIM_DOT_SECONDS
		local x = startX + vx * t
		local y = startY + vy * t - 0.5 * ArenaConfig.Gravity * t * t
		visible = visible and x >= 0 and x <= Terrain.Width() and y > Terrain.HeightAt(ArenaContext.heights, x)
		if not visible then
			hideDot(index, dot)
			continue
		end
		dotShown[index] = true
		dot.Position = ArenaContext.WorldPosition(x, y)
		dot.Transparency = 0.15 + 0.75 * (index / AIM_DOTS)
	end
end

local function updateRing()
	local current = ring
	if not current then
		return
	end
	local pivot, radius = pivotOnScreen()
	local shown = pivot ~= nil and ArenaContext.CanAim()
	if current.shown ~= shown then
		current.shown = shown
		current.root.Visible = shown
	end
	if not pivot or not shown then
		return
	end

	local angle, power = ArenaContext.angle, ArenaContext.power
	current.root.Position = UDim2.fromOffset(pivot.X, pivot.Y)
	current.root.Size = UDim2.fromOffset(radius * 2, radius * 2)
	local active = ArenaContext.drag ~= nil
	current.stroke.Transparency = if active then 0.1 else AIM_IDLE_TRANSPARENCY
	current.circle.BackgroundTransparency = if active then 0.82 else 0.92

	local fraction = power / TankConfig.PowerMax
	local radians = math.rad(angle)
	local reach = Vector2.new(math.cos(radians), -math.sin(radians)) * radius * fraction
	local color = AIM_LOW_COLOR:Lerp(AIM_HIGH_COLOR, fraction)
	current.line.Size = UDim2.fromOffset(reach.Magnitude, AIM_LINE_WIDTH)
	current.line.Position = UDim2.new(0.5, reach.X / 2, 0.5, reach.Y / 2)
	current.line.Rotation = -angle
	current.line.BackgroundColor3 = color
	current.knob.Position = UDim2.new(0.5, reach.X, 0.5, reach.Y)
	current.knob.BackgroundColor3 = color
	current.readout.Position = UDim2.new(0.5, reach.X, 0.5, reach.Y - AIM_KNOB_SIZE / 2 - 4)
	current.readout.Text = `{math.floor(angle + 0.5)}°  ·  {math.floor(power + 0.5)}`
end

AimGuide.PivotOnScreen = pivotOnScreen

function AimGuide.Build(screen: ScreenGui, container: Instance)
	ring = buildRing(screen)
	local folder = ArenaContext.MakeFolder("AimGuide", container)
	for index = 1, AIM_DOTS do
		local dot = ArenaContext.MakePart(Vector3.one * AIM_DOT_SIZE, Color3.new(1, 1, 1), folder)
		dot.Name = `Dot_{index}`
		dot.Shape = Enum.PartType.Ball
		dot.Material = Enum.Material.Neon
		dot.Transparency = 1
		dots[index] = dot
		dotShown[index] = false
	end
end

function AimGuide.Update()
	updateDots()
	updateRing()
end

function AimGuide.Reset()
	table.clear(dots)
	table.clear(dotShown)
	ring = nil
end

return AimGuide
