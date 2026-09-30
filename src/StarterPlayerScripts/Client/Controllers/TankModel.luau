--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)

local TREAD_COLOR = Color3.fromRGB(46, 46, 52)
local WHEEL_COLOR = Color3.fromRGB(28, 28, 32)
local WRECK_COLOR = Color3.fromRGB(38, 34, 32)
local TREAD_HEIGHT = 1.4
local HULL_HEIGHT = 1.4
local WHEEL_SIZE = 1.1
local WHEEL_COUNT = 4
local TURRET_SIZE = 3
local BARREL_THICKNESS = 0.8
local MAX_TILT = math.rad(28)
local WRECK_DROOP = -20

type Piece = { part: Part, offset: CFrame, color: Color3 }

export type Model = {
	pieces: { Piece },
	hull: Part,
	barrel: Part,
	barrelColor: Color3,
}

local TankModel = {}

local function makePart(size: Vector3, color: Color3, parent: Instance, name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Size = size
	part.Color = color
	part.Parent = parent
	return part
end

function TankModel.Build(color: Color3, parent: Instance, name: string): Model
	local size = TankConfig.BodySize
	local model = Instance.new("Model")
	model.Name = name
	model.Parent = parent

	local pieces: { Piece } = {}
	local function add(part: Part, offset: CFrame)
		table.insert(pieces, { part = part, offset = offset, color = part.Color })
	end

	add(makePart(Vector3.new(size.X, TREAD_HEIGHT, size.Z + 0.2), TREAD_COLOR, model, "Tread"), CFrame.new(0, TREAD_HEIGHT / 2, 0))

	local spacing = (size.X - WHEEL_SIZE * 1.4) / (WHEEL_COUNT - 1)
	for index = 1, WHEEL_COUNT do
		local wheel = makePart(Vector3.new(0.4, WHEEL_SIZE, WHEEL_SIZE), WHEEL_COLOR, model, "Wheel")
		wheel.Shape = Enum.PartType.Cylinder
		local x = -size.X / 2 + WHEEL_SIZE * 0.7 + (index - 1) * spacing
		add(wheel, CFrame.new(x, TREAD_HEIGHT / 2, size.Z / 2 + 0.25) * CFrame.Angles(0, math.pi / 2, 0))
	end

	local hull = makePart(Vector3.new(size.X - 1, HULL_HEIGHT, size.Z - 0.6), color, model, "Hull")
	add(hull, CFrame.new(0, TREAD_HEIGHT + HULL_HEIGHT / 2 - 0.1, 0))

	local turret = makePart(Vector3.one * TURRET_SIZE, color:Lerp(Color3.new(1, 1, 1), 0.15), model, "Turret")
	turret.Shape = Enum.PartType.Ball
	add(turret, CFrame.new(0, size.Y, 0))

	local barrelColor = color:Lerp(Color3.new(0, 0, 0), 0.35)
	local barrel = makePart(Vector3.new(TankConfig.BarrelLength, BARREL_THICKNESS, BARREL_THICKNESS), barrelColor, model, "Barrel")

	return { pieces = pieces, hull = hull, barrel = barrel, barrelColor = barrelColor }
end

-- Tilt follows the ground under the tracks; the barrel keeps its world angle so aim reads the same on a slope.
function TankModel.Pose(model: Model, base: Vector3, groundLeft: number, groundRight: number, angle: number, wrecked: boolean)
	local size = TankConfig.BodySize
	local tilt = math.clamp(math.atan2(groundRight - groundLeft, size.X), -MAX_TILT, MAX_TILT)
	local root = CFrame.new(base) * CFrame.Angles(0, 0, tilt)
	for _, piece in model.pieces do
		piece.part.CFrame = root * piece.offset
		piece.part.Color = if wrecked then WRECK_COLOR else piece.color
	end

	local shown = if wrecked then (if angle > 90 then 180 - WRECK_DROOP else WRECK_DROOP) else angle
	local radians = math.rad(shown)
	local pivot = base + Vector3.new(0, size.Y, 0)
	local direction = Vector3.new(math.cos(radians), math.sin(radians), 0)
	model.barrel.CFrame = CFrame.new(pivot + direction * (TankConfig.BarrelLength / 2)) * CFrame.Angles(0, 0, radians)
	model.barrel.Color = if wrecked then WRECK_COLOR else model.barrelColor
end

return TankModel
