--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local ArenaScale = require("../Fx/ArenaScale")
local ArenaContext = require("./ArenaContext")

-- A dot for every this much flight time, so a harder shot spreads them further out. Scaled from the 0.07 s the guide
-- had at 1.6 SpeedPerPower, so a power number draws the same arc it did then.
local AIM_DOTS = 10
local AIM_DOT_SECONDS = 0.07 * 1.6 / ArenaConfig.SpeedPerPower
-- Dots never sit closer than this many screen pixels, so a soft shot or a zoomed-out view never clumps into a blob.
local AIM_DOT_MIN_GAP_PIXELS = 22
-- A cone weapon's straight guide places a dot every this many studs.
local CONE_DOT_SPACING = 5.5
-- The weapon's upgrade perk: each level past 1 lengthens its guide by this many dots.
local AIM_DOTS_PER_LEVEL = 2
local AIM_DOT_POOL = AIM_DOTS + AIM_DOTS_PER_LEVEL * (WeaponUpgradeConfig.MaxLevel - 1)
local AIM_STEP_SECONDS = 0.01
local AIM_MAX_SECONDS = 4
-- Dots are sized in screen pixels, so they read the same at every zoom: the first this big, shrinking to the last.
local AIM_DOT_PIXELS = 12
local AIM_DOT_END_PIXELS = 6
-- The ink ring round each dot, in pixels a side.
local AIM_DOT_OUTLINE = 3
-- Those pixel sizes are for a screen this tall; others scale them, within these bounds, so a phone's arc stays fine.
local AIM_DOT_SCREEN = 760
local AIM_DOT_MIN_SCALE, AIM_DOT_MAX_SCALE = 0.5, 1.3
-- How much the last dot's ink rim fades. The white core never fades: see-through, it showed the ink behind it and
-- read grey.
local AIM_DOT_FADE = 0.35
local AIM_DOT_COLOR = Color3.fromRGB(255, 255, 255)
local AIM_INK_COLOR = Color3.fromRGB(21, 23, 28)
-- A drag this long (a share of the screen's height) sweeps power from nothing to full, so a phone's small
-- screen still gives fine control. At 0.32 a cursor a third of the screen away was already full power.
local AIM_REACH_SCREEN = 0.5
local AIM_TEMPLATE_FOLDER = "Assets"
local AIM_TEMPLATE = "AimRing"
-- Pixels between the bottom of the tank and the readout under it.
local READOUT_GAP = 6
-- The readout shrinks with the screen (ScreenFit), but no smaller than this, so it stays as readable as the HUD's labels.
local READOUT_MIN_FIT = 0.6

local AimGuide = {}

type Dot = { core: Part, ink: Part }

local dots: { Dot } = {}
local dotShown: { boolean } = {}
local readout: TextLabel? = nil
local readoutSize = UDim2.new()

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
	local point = ArenaScale.Screen(ArenaContext.WorldPosition(x, y))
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

local function hideDot(index: number, dot: Dot)
	if dotShown[index] then
		dotShown[index] = false
		dot.core.Transparency = 1
		dot.ink.Transparency = 1
	end
end

local function weaponLevel(id: string): number
	local levels = Loader.WeaponLevelsController
	if ArenaContext.baseWeapons or not levels then
		return 1
	end
	return math.clamp(levels:GetLevel(id), 1, WeaponUpgradeConfig.MaxLevel)
end

-- Points along the first moments of the shell's flight, ignoring wind: one every AIM_DOT_SECONDS, at least `minGap`
-- studs apart.
local function arcPoints(
	startX: number,
	startY: number,
	angle: number,
	speed: number,
	count: number,
	minGap: number
): { Vector2 }
	local radians = math.rad(angle)
	local vx, vy = math.cos(radians) * speed, math.sin(radians) * speed
	local points: { Vector2 } = {}
	local last = Vector2.new(startX, startY)
	local nextAt = AIM_DOT_SECONDS
	local t = 0
	while #points < count and t < AIM_MAX_SECONDS do
		t += AIM_STEP_SECONDS
		local point = Vector2.new(startX + vx * t, startY + vy * t - 0.5 * ArenaConfig.Gravity * t * t)
		if t >= nextAt and (point - last).Magnitude >= minGap then
			table.insert(points, point)
			last = point
			nextAt = t + AIM_DOT_SECONDS
		end
	end
	return points
end

-- A cone weapon reaches only as far as its cloud, in a straight line, so its guide stops where the cloud does.
local function conePoints(
	startX: number,
	startY: number,
	angle: number,
	weapon: WeaponConfig.Weapon,
	spacing: number
): { Vector2 }
	local share = (ArenaContext.power - TankConfig.PowerMin) / (TankConfig.PowerMax - TankConfig.PowerMin)
	local minRange = weapon.tune.minRange or 0
	local range = weapon.radius * (minRange + (1 - minRange) * math.clamp(share, 0, 1))
	local direction = Vector2.new(math.cos(math.rad(angle)), math.sin(math.rad(angle)))
	local points: { Vector2 } = {}
	for index = 1, math.min(AIM_DOT_POOL, math.floor(range / spacing)) do
		table.insert(points, Vector2.new(startX, startY) + direction * spacing * index)
	end
	return points
end

-- Shows only the first stretch of flight and ignores wind, so reading the wind is still the player's job.
local function updateDots()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local studsPerPixel = ArenaContext.viewWidth / math.max(1, camera.ViewportSize.X)
	local screenScale = math.clamp(camera.ViewportSize.Y / AIM_DOT_SCREEN, AIM_DOT_MIN_SCALE, AIM_DOT_MAX_SCALE)
	local look = camera.CFrame.LookVector
	local mine = ArenaContext.MyTank()
	local visible = ArenaContext.CanAim() and mine ~= nil
	local angle, power = ArenaContext.angle, ArenaContext.power
	local weaponId = ArenaContext.weaponId
	local weapon = WeaponConfig.Weapons[weaponId]
	local minGap = AIM_DOT_MIN_GAP_PIXELS * screenScale * studsPerPixel
	local points: { Vector2 } = {}
	if visible and mine then
		local startX, startY = Ballistics.Muzzle(mine.x, mine.y + TankConfig.BodySize.Y, angle)
		if weapon and weapon.behavior == "Cone" then
			points = conePoints(startX, startY, angle, weapon, math.max(CONE_DOT_SPACING, minGap))
		else
			local speed = power * ArenaConfig.SpeedPerPower * (if weapon then weapon.speedMul else 1)
			local count = AIM_DOTS + AIM_DOTS_PER_LEVEL * (weaponLevel(weaponId) - 1)
			points = arcPoints(startX, startY, angle, speed, count, minGap)
		end
	end
	local width = Terrain.Width(ArenaContext.heights)
	for index, dot in dots do
		local point: Vector2? = points[index]
		local x, y = if point then point.X else -1, if point then point.Y else 0
		visible = visible and x >= 0 and x <= width and y > Terrain.HeightAt(ArenaContext.heights, x)
		if not visible then
			hideDot(index, dot)
			continue
		end
		dotShown[index] = true
		local along = (index - 1) / math.max(1, #points - 1)
		local pixels = (AIM_DOT_PIXELS + (AIM_DOT_END_PIXELS - AIM_DOT_PIXELS) * along) * screenScale
		local size = pixels * studsPerPixel
		local inkSize = (pixels + AIM_DOT_OUTLINE * 2 * screenScale) * studsPerPixel
		local position = ArenaContext.WorldPosition(x, y)
		local fade = AIM_DOT_FADE * along
		dot.core.Size = ArenaScale.Vector(Vector3.one * size)
		dot.core.Position = ArenaScale.Out(position)
		dot.core.Transparency = 0
		-- Pushed back from the camera so the white dot sits in front and only the ink's rim shows round it.
		dot.ink.Size = ArenaScale.Vector(Vector3.one * inkSize)
		dot.ink.Position = ArenaScale.Out(position + look * inkSize)
		dot.ink.Transparency = fade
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
	local fit = math.max(ScreenFit.Scale(), READOUT_MIN_FIT)
	label.Size = UDim2.fromOffset(readoutSize.X.Offset * fit, readoutSize.Y.Offset * fit)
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
	readoutSize = if readout then readout.Size else UDim2.new()
	local folder = ArenaContext.MakeFolder("AimGuide", container)
	local function ball(name: string, color: Color3, material: Enum.Material): Part
		local part = ArenaContext.MakePart(Vector3.one, color, folder)
		part.Name = name
		part.Shape = Enum.PartType.Ball
		part.Material = material
		part.Transparency = 1
		return part
	end
	for index = 1, AIM_DOT_POOL do
		dots[index] = {
			core = ball(`Dot_{index}`, AIM_DOT_COLOR, Enum.Material.Neon),
			ink = ball(`DotInk_{index}`, AIM_INK_COLOR, Enum.Material.SmoothPlastic),
		}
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
