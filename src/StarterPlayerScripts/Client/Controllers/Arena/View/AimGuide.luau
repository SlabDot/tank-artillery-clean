--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Ballistics)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local ArenaContext = require(script.Parent:WaitForChild("ArenaContext"))

local AIM_DOTS = 16
local AIM_DOT_SECONDS = 0.06
local AIM_DOT_SIZE = 1.15
-- The first dot's transparency and how much the last one fades on top of it.
local AIM_DOT_ALPHA = 0.05
local AIM_DOT_FADE = 0.45
-- A drag this long (a share of the screen's height) sweeps power from nothing to full, so a phone's small
-- screen still gives fine control.
local AIM_REACH_SCREEN = 0.32
local AIM_TEMPLATE_FOLDER = "Assets"
local AIM_TEMPLATE = "AimRing"
local AIM_LOW_COLOR = Color3.fromRGB(255, 226, 120)
local AIM_HIGH_COLOR = Color3.fromRGB(240, 80, 60)
-- Pixels between the bottom of the tank and the readout under it.
local READOUT_GAP = 6

local AimGuide = {}

local dots: { Part } = {}
local dotShown: { boolean } = {}
local readout: TextLabel? = nil

-- Only the readout is taken from the authored AimRing; the arc of dots is the whole aim guide.
local function buildReadout(screen: ScreenGui): TextLabel?
	local folder = ReplicatedStorage:FindFirstChild(AIM_TEMPLATE_FOLDER)
	local template = folder and folder:FindFirstChild(AIM_TEMPLATE)
	local source = template and template:FindFirstChild("readout")
	if not source or not source:IsA("TextLabel") then
		warn(`[AimGuide] ReplicatedStorage.{AIM_TEMPLATE_FOLDER}.{AIM_TEMPLATE}.readout is missing, so there is no aim readout`)
		return nil
	end
	local label = source:Clone()
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Visible = false
	label.Parent = screen
	return label
end

local function onScreen(x: number, y: number): Vector2?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end
	local point = camera:WorldToViewportPoint(ArenaContext.WorldPosition(x, y))
	return Vector2.new(point.X, point.Y)
end

-- The point aim drags are measured from (the top of the player's tank) and the drag length that is full power.
local function pivotOnScreen(): (Vector2?, number)
	local camera = Workspace.CurrentCamera
	local mine = ArenaContext.MyTank()
	if not camera or not mine then
		return nil, 0
	end
	return onScreen(mine.displayX, mine.displayY + TankConfig.BodySize.Y), camera.ViewportSize.Y * AIM_REACH_SCREEN
end

local function hideDot(index: number, dot: Part)
	if dotShown[index] then
		dotShown[index] = false
		dot.Transparency = 1
	end
end

-- Shows only the first moments of flight and ignores wind, so reading the wind is still the player's job. The
-- dots warm from yellow to red with power.
local function updateDots()
	local mine = ArenaContext.MyTank()
	local visible = ArenaContext.CanAim()
	local angle, power = ArenaContext.angle, ArenaContext.power
	local weapon = WeaponConfig.Weapons[ArenaContext.weaponId]
	local speed = power * ArenaConfig.SpeedPerPower * (if weapon then weapon.speedMul else 1)
	local radians = math.rad(angle)
	local vx, vy = math.cos(radians) * speed, math.sin(radians) * speed
	local color = AIM_LOW_COLOR:Lerp(AIM_HIGH_COLOR, math.clamp(power / TankConfig.PowerMax, 0, 1))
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
		dot.Color = color
		dot.Transparency = AIM_DOT_ALPHA + AIM_DOT_FADE * (index / AIM_DOTS)
	end
end

local function updateReadout()
	local label = readout
	if not label then
		return
	end
	local mine = ArenaContext.MyTank()
	local base = if mine and ArenaContext.CanAim() then onScreen(mine.displayX, mine.displayY) else nil
	label.Visible = base ~= nil
	if not base then
		return
	end
	label.Position = UDim2.fromOffset(base.X, base.Y + READOUT_GAP)
	label.Text = `{math.floor(ArenaContext.power + 0.5)}  ·  {math.floor(ArenaContext.angle + 0.5)}°`
end

AimGuide.PivotOnScreen = pivotOnScreen

-- The aim's own point on screen: out from the pivot along `angle`, as far as `power` reaches. Drags move it.
function AimGuide.HandleOnScreen(angle: number, power: number): Vector2?
	local pivot, radius = pivotOnScreen()
	if not pivot or radius <= 0 then
		return nil
	end
	local radians = math.rad(angle)
	return pivot + Vector2.new(math.cos(radians), -math.sin(radians)) * radius * power / TankConfig.PowerMax
end

function AimGuide.Build(screen: ScreenGui, container: Instance)
	readout = buildReadout(screen)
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
	updateReadout()
end

function AimGuide.Reset()
	table.clear(dots)
	table.clear(dotShown)
	readout = nil
end

return AimGuide
