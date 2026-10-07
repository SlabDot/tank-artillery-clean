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
local AIM_TEMPLATE_FOLDER = "Assets"
local AIM_TEMPLATE = "AimRing"
local AIM_LOW_COLOR = Color3.fromRGB(255, 226, 120)
local AIM_HIGH_COLOR = Color3.fromRGB(240, 80, 60)
-- Disc and rim transparency while idle and while the player drags to aim.
local DISC_IDLE, DISC_ACTIVE = 0.93, 0.87
local RIM_IDLE, RIM_ACTIVE = 0.7, 0.35
-- The tip gives a small, quick pulse so the aim point stays easy to find without blurring anything.
local TIP_PULSE_SPEED = 6
local TIP_PULSE_SIZE = 0.12
-- The diamond tip is a square turned 45 degrees.
local TIP_TURN = 45
-- The beam is a cone of light: rays fanned this many degrees either side of the aim, each tagged in Studio
-- with a Spread attribute from -1 (one edge) to 1 (the other), so the bright middle fades out to the sides.
local CONE_SPREAD = 6
local SPREAD_ATTRIBUTE = "Spread"
-- The cone is filled by two halves tagged Side 1 (toward the higher angle) and -1. Each is a rectangle whose
-- UIGradient turns clear past its diagonal, leaving a right triangle. Gradient rotation is measured in screen
-- pixels, so it is turned square to the diagonal, which sits CONE_SPREAD degrees off the aim line.
local SIDE_ATTRIBUTE = "Side"

type Ring = {
	root: GuiObject,
	disc: GuiObject?,
	rim: UIStroke?,
	guide: GuiObject?,
	rays: { { frame: GuiObject, spread: number } },
	fills: { { frame: GuiObject, side: number } },
	tip: GuiObject?,
	tipPulse: UIScale?,
	readout: TextLabel?,
	shown: boolean,
}

local AimGuide = {}

local dots: { Part } = {}
local dotShown: { boolean } = {}
local ring: Ring? = nil

local function child(parent: Instance, name: string): GuiObject?
	local found = parent:FindFirstChild(name)
	return if found and found:IsA("GuiObject") then found else nil
end

-- The ring is authored as ReplicatedStorage.Assets.AimRing: a disc, a guide to the rim, the power beam, its tip
-- and the readout.
local function buildRing(screen: ScreenGui): Ring?
	local folder = ReplicatedStorage:FindFirstChild(AIM_TEMPLATE_FOLDER)
	local template = folder and folder:FindFirstChild(AIM_TEMPLATE)
	if not template or not template:IsA("GuiObject") then
		warn(`[AimGuide] ReplicatedStorage.{AIM_TEMPLATE_FOLDER}.{AIM_TEMPLATE} is missing, so there is no aim ring`)
		return nil
	end
	local root = template:Clone()
	local rays, fills = {}, {}
	local cone = root:FindFirstChild("cone")
	for _, part in if cone then cone:GetChildren() else {} do
		local spread, side = part:GetAttribute(SPREAD_ATTRIBUTE), part:GetAttribute(SIDE_ATTRIBUTE)
		if part:IsA("GuiObject") and type(spread) == "number" then
			table.insert(rays, { frame = part, spread = spread })
		elseif part:IsA("GuiObject") and type(side) == "number" then
			local gradient = part:FindFirstChildOfClass("UIGradient")
			if gradient then
				gradient.Rotation = side * (90 - CONE_SPREAD)
			end
			table.insert(fills, { frame = part, side = side })
		end
	end
	if #rays == 0 then
		warn(`[AimGuide] {AIM_TEMPLATE} has no cone rays`)
		root:Destroy()
		return nil
	end
	root.Visible = false
	root.Parent = screen
	local disc = child(root, "disc")
	local rim = disc and disc:FindFirstChild("rim")
	local tip = child(root, "tip")
	local readout = root:FindFirstChild("readout")
	return {
		root = root,
		disc = disc,
		rim = if rim and rim:IsA("UIStroke") then rim else nil,
		guide = child(root, "guide"),
		rays = rays,
		fills = fills,
		tip = tip,
		tipPulse = tip and tip:FindFirstChildOfClass("UIScale"),
		readout = if readout and readout:IsA("TextLabel") then readout else nil,
		shown = false,
	}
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
	if current.disc then
		current.disc.BackgroundTransparency = if active then DISC_ACTIVE else DISC_IDLE
	end
	if current.rim then
		current.rim.Transparency = if active then RIM_ACTIVE else RIM_IDLE
	end

	local fraction = power / TankConfig.PowerMax
	local radians = math.rad(angle)
	local direction = Vector2.new(math.cos(radians), -math.sin(radians))
	local reach = direction * radius * fraction
	-- GUI rotation turns a frame about its centre, so each line is centred halfway along its length.
	local function lay(line: GuiObject, degrees: number, length: number)
		local turned = math.rad(degrees)
		local half = Vector2.new(math.cos(turned), -math.sin(turned)) * length / 2
		line.Size = UDim2.fromOffset(length, line.Size.Y.Offset)
		line.Position = UDim2.new(0.5, half.X, 0.5, half.Y)
		line.Rotation = -degrees
	end
	for _, ray in current.rays do
		lay(ray.frame, angle + ray.spread * CONE_SPREAD, reach.Magnitude)
	end
	local length = reach.Magnitude
	local width = length * math.tan(math.rad(CONE_SPREAD))
	local outward = Vector2.new(-math.sin(radians), -math.cos(radians))
	for _, fill in current.fills do
		local center = reach / 2 + outward * fill.side * width / 2
		fill.frame.Size = UDim2.fromOffset(length, width)
		fill.frame.Position = UDim2.new(0.5, center.X, 0.5, center.Y)
		fill.frame.Rotation = -angle
	end
	if current.guide then
		lay(current.guide, angle, radius)
	end
	local tip = current.tip
	if tip then
		tip.Position = UDim2.new(0.5, reach.X, 0.5, reach.Y)
		tip.Rotation = TIP_TURN - angle
		tip.BackgroundColor3 = AIM_LOW_COLOR:Lerp(AIM_HIGH_COLOR, fraction)
	end
	if current.tipPulse then
		current.tipPulse.Scale = 1 + math.abs(math.sin(os.clock() * TIP_PULSE_SPEED)) * TIP_PULSE_SIZE
	end
	if current.readout then
		current.readout.Text = `{math.floor(power + 0.5)}  ·  {math.floor(angle + 0.5)}°`
	end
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
