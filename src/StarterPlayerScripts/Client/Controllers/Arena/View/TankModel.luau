--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local TankPaint = require(script.Parent:WaitForChild("TankPaint"))

local CHAR_COLOR = Color3.fromRGB(38, 33, 31)
local EYE_COLOR = Color3.fromRGB(255, 255, 255)
local PUPIL_COLOR = Color3.fromRGB(18, 18, 24)
local CHEEK_COLOR = Color3.fromRGB(255, 120, 140)
local SMOKE_COLOR = Color3.fromRGB(78, 74, 72)
local SURRENDER_COLOR = Color3.fromRGB(246, 246, 240)

local TREAD_HEIGHT = 1.4
local HULL_HEIGHT = 1.4
local HULL_INSET = 1
local WHEEL_SIZE = 1.1
local WHEEL_COUNT = 4
local TURRET_SIZE = Vector3.new(3.6, 3.1, 3.4)
local BARREL_THICKNESS = 0.8
local MUZZLE_SIZE = Vector3.new(0.7, 1.15, 1.15)
local EYE_SIZE = Vector3.new(0.95, 1.25, 0.5)
local EYE_X = 0.6
local EYE_Y = 0.15
local EYE_Z = 1.5
local PUPIL_SIZE = Vector3.new(0.46, 0.58, 0.2)
local PUPIL_Z = 1.8
local PUPIL_REACH = Vector2.new(0.22, 0.28)
local SHINE_SIZE = 0.17
local BROW_SIZE = Vector3.new(0.8, 0.17, 0.16)
local BROW_Y = 1
local BROW_Z = 1.3
local BROW_ANGLE = 0.3
local CHEEK_SIZE = Vector3.new(0.55, 0.3, 0.1)
local CROSS_SIZE = Vector3.new(0.95, 0.18, 0.1)
local HATCH_SIZE = Vector3.new(0.25, 1.3, 1.3)
local ANTENNA_X = 2.5
local ANTENNA_Z = -1
local ANTENNA_LENGTH = 3.4
local ANTENNA_THICKNESS = 0.14
local FLAG_SIZE = Vector3.new(1.4, 0.85, 0.08)

local MAX_TILT = math.rad(28)
local WRECK_DROOP = -20
local DAZED_TILT = math.rad(12)
local BOB_HEIGHT = 0.07
local BOB_SPEED = 3.2
local BLINK_PERIOD = 3.8
local BLINK_SECONDS = 0.13
local BLINK_SQUASH = 0.12
local SWAY_ANGLE = 0.07
local SWAY_SPEED = 3.4
local LEAN_PER_SPEED = 0.05
local MAX_LEAN = 0.45
local LEAN_RESPONSE = 8
local WAVE_ANGLE = 0.55
local WAVE_SPEED = 7
local WRECK_WAVE_SPEED = 2
local MAX_WHEEL_STEP = 5
local SMOKE_PUFFS = 3
local SMOKE_RATE = 0.45
local SMOKE_RISE = 5
local SMOKE_SIZE_MIN = 0.8
local SMOKE_SIZE_GROW = 2.2
local SMOKE_START_TRANSPARENCY = 0.25
local CHAR_BLEND = 0.8

type Frame = "root" | "body" | "head"
type Show = "always" | "alive" | "wreck"

type Piece = { part: Part, offset: CFrame, frame: Frame }
type Look = {
	part: Part,
	color: Color3,
	material: Enum.Material,
	transparency: number,
	show: Show,
	char: boolean,
	role: TankPaint.Role?,
}
type Spoke = { part: Part, x: number }

export type Model = {
	pieces: { Piece },
	hull: Part,
	barrel: Part,
	barrelColor: Color3,
	muzzle: Part,
	looks: { Look },
	eyes: { Part },
	pupils: { Part },
	shines: { Part },
	spokes: { Spoke },
	smoke: { Part },
	hatch: Part,
	antenna: Part,
	antennaTip: Part,
	flag: Part,
	flagColor: Color3,
	phase: number,
	wrecked: boolean?,
	blinking: boolean,
	lastX: number?,
	lastTime: number,
	spin: number,
	lean: number,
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

local function makeCylinder(size: Vector3, color: Color3, parent: Instance, name: string): Part
	local part = makePart(size, color, parent, name)
	part.Shape = Enum.PartType.Cylinder
	return part
end

-- Ball parts are always spheres; a sphere mesh stretches to any size, which the ellipse eyes and dome need.
local function makeBlob(size: Vector3, color: Color3, parent: Instance, name: string): Part
	local part = makePart(size, color, parent, name)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
	return part
end

local function charred(color: Color3): Color3
	return color:Lerp(CHAR_COLOR, CHAR_BLEND)
end

-- `color` is the seat or team colour: it keeps the flag, and paints the body when no skin scheme is given.
function TankModel.Build(color: Color3, parent: Instance, name: string, scheme: TankPaint.Scheme?): Model
	local paint = scheme or TankPaint.FromColor(color)
	local function tint(role: TankPaint.Role): Color3
		return TankPaint.RoleColor(paint, role)
	end
	local size = TankConfig.BodySize
	local instance = Instance.new("Model")
	instance.Name = name
	instance.Parent = parent

	local pieces: { Piece } = {}
	local looks: { Look } = {}
	local function track(part: Part, show: Show?, char: boolean?, role: TankPaint.Role?): Part
		table.insert(looks, {
			part = part,
			color = part.Color,
			material = part.Material,
			transparency = part.Transparency,
			show = show or "always",
			char = if char == nil then true else char,
			role = role,
		})
		return part
	end
	local function add(part: Part, frame: Frame, offset: CFrame, show: Show?, char: boolean?, role: TankPaint.Role?): Part
		table.insert(pieces, { part = part, offset = offset, frame = frame })
		return track(part, show, char, role)
	end

	local alongZ = CFrame.Angles(0, math.pi / 2, 0)
	local treadCore = size.X - TREAD_HEIGHT
	local tread = makePart(Vector3.new(treadCore, TREAD_HEIGHT, size.Z), tint("tread"), instance, "Tread")
	add(tread, "root", CFrame.new(0, TREAD_HEIGHT / 2, 0), nil, nil, "tread")
	for _, side in { -1, 1 } do
		local cap = makeCylinder(Vector3.new(size.Z, TREAD_HEIGHT, TREAD_HEIGHT), tint("tread"), instance, "TreadCap")
		add(cap, "root", CFrame.new(side * treadCore / 2, TREAD_HEIGHT / 2, 0) * alongZ, nil, nil, "tread")
	end

	local spokes: { Spoke } = {}
	local wheelZ = size.Z / 2 + 0.15
	local spacing = (size.X - WHEEL_SIZE * 1.4) / (WHEEL_COUNT - 1)
	for index = 1, WHEEL_COUNT do
		local x = -size.X / 2 + WHEEL_SIZE * 0.7 + (index - 1) * spacing
		local wheel = makeCylinder(Vector3.new(0.45, WHEEL_SIZE, WHEEL_SIZE), tint("wheel"), instance, "Wheel")
		add(wheel, "root", CFrame.new(x, TREAD_HEIGHT / 2, wheelZ) * alongZ, nil, nil, "wheel")
		local spoke = makePart(Vector3.new(0.16, WHEEL_SIZE * 0.8, 0.08), tint("spoke"), instance, "Spoke")
		track(spoke, nil, nil, "spoke")
		table.insert(spokes, { part = spoke, x = x })
	end

	local hullY = TREAD_HEIGHT + HULL_HEIGHT / 2 - 0.1
	local hullCore = size.X - HULL_INSET - HULL_HEIGHT
	local hullDepth = size.Z - 0.6
	local hull = makePart(Vector3.new(hullCore, HULL_HEIGHT, hullDepth), tint("hull"), instance, "Hull")
	add(hull, "body", CFrame.new(0, hullY, 0), nil, nil, "hull")
	for _, side in { -1, 1 } do
		local cap = makeCylinder(Vector3.new(hullDepth, HULL_HEIGHT, HULL_HEIGHT), tint("hull"), instance, "HullCap")
		add(cap, "body", CFrame.new(side * hullCore / 2, hullY, 0) * alongZ, nil, nil, "hull")
	end
	local stripe = makePart(Vector3.new(hullCore, 0.28, 0.06), tint("accent"), instance, "Stripe")
	add(stripe, "body", CFrame.new(0, hullY + 0.25, hullDepth / 2 + 0.03), nil, nil, "accent")

	local turret = makeBlob(TURRET_SIZE, tint("turret"), instance, "Turret")
	add(turret, "head", CFrame.identity, nil, nil, "turret")

	local eyes: { Part } = {}
	local pupils: { Part } = {}
	local shines: { Part } = {}
	for _, side in { -1, 1 } do
		local eye = makeBlob(EYE_SIZE, EYE_COLOR, instance, "Eye")
		add(eye, "head", CFrame.new(side * EYE_X, EYE_Y, EYE_Z), "alive", false)
		table.insert(eyes, eye)
		table.insert(pupils, track(makeBlob(PUPIL_SIZE, PUPIL_COLOR, instance, "Pupil"), "alive", false))
		table.insert(shines, track(makeBlob(Vector3.one * SHINE_SIZE, EYE_COLOR, instance, "Shine"), "alive", false))

		local brow = makePart(BROW_SIZE, tint("brow"), instance, "Brow")
		local browOffset = CFrame.new(side * EYE_X, BROW_Y, BROW_Z) * CFrame.Angles(0, 0, side * BROW_ANGLE)
		add(brow, "head", browOffset, nil, nil, "brow")

		local cheek = makeBlob(CHEEK_SIZE, CHEEK_COLOR, instance, "Cheek")
		cheek.Transparency = 0.35
		add(cheek, "head", CFrame.new(side * (EYE_X + 0.45), EYE_Y - 0.55, EYE_Z - 0.05), "alive", false)

		for _, slant in { 1, -1 } do
			local bar = makePart(CROSS_SIZE, PUPIL_COLOR, instance, "DeadEye")
			local offset = CFrame.new(side * EYE_X, EYE_Y, PUPIL_Z) * CFrame.Angles(0, 0, slant * math.pi / 4)
			add(bar, "head", offset, "wreck", false)
		end
	end

	local hatch = track(makeCylinder(HATCH_SIZE, tint("accent"), instance, "Hatch"), nil, nil, "accent")

	local antennaSize = Vector3.new(ANTENNA_THICKNESS, ANTENNA_LENGTH, ANTENNA_THICKNESS)
	local antenna = track(makePart(antennaSize, tint("tread"), instance, "Antenna"), nil, nil, "tread")
	local antennaTip = track(makeBlob(Vector3.one * 0.4, tint("accent"), instance, "AntennaTip"), nil, nil, "accent")
	local flagColor = TankPaint.FlagColor(color)
	local flag = track(makePart(FLAG_SIZE, flagColor, instance, "Flag"), "always", false)

	local barrelColor = tint("barrel")
	local barrelSize = Vector3.new(TankConfig.BarrelLength, BARREL_THICKNESS, BARREL_THICKNESS)
	local barrel = track(makeCylinder(barrelSize, barrelColor, instance, "Barrel"), nil, nil, "barrel")
	local muzzle = track(makeCylinder(MUZZLE_SIZE, tint("muzzle"), instance, "Muzzle"), nil, nil, "muzzle")

	local smoke: { Part } = {}
	for _ = 1, SMOKE_PUFFS do
		local puff = makeBlob(Vector3.one, SMOKE_COLOR, instance, "Smoke")
		puff.Transparency = 1
		table.insert(smoke, puff)
	end

	local model: Model = {
		pieces = pieces,
		hull = hull,
		barrel = barrel,
		barrelColor = barrelColor,
		muzzle = muzzle,
		looks = looks,
		eyes = eyes,
		pupils = pupils,
		shines = shines,
		spokes = spokes,
		smoke = smoke,
		hatch = hatch,
		antenna = antenna,
		antennaTip = antennaTip,
		flag = flag,
		flagColor = flagColor,
		phase = math.random() * BLINK_PERIOD,
		wrecked = nil,
		blinking = false,
		lastX = nil,
		lastTime = os.clock(),
		spin = 0,
		lean = 0,
	}
	TankModel.ApplyScheme(model, paint)
	return model
end

local function setBlink(model: Model, blinking: boolean)
	model.blinking = blinking
	local eyeSize = if blinking then Vector3.new(EYE_SIZE.X, EYE_SIZE.Y * BLINK_SQUASH, EYE_SIZE.Z) else EYE_SIZE
	for _, eye in model.eyes do
		eye.Size = eyeSize
	end
	local hidden = if blinking then 1 else 0
	for _, pupil in model.pupils do
		pupil.Transparency = hidden
	end
	for _, shine in model.shines do
		shine.Transparency = hidden
	end
end

local function applyState(model: Model, wrecked: boolean)
	model.wrecked = wrecked
	setBlink(model, false)
	for _, look in model.looks do
		local visible = look.show == "always" or (look.show == "wreck") == wrecked
		look.part.Transparency = if visible then look.transparency else 1
		local charring = wrecked and look.char
		look.part.Color = if charring then charred(look.color) else look.color
		local glowing = look.material == Enum.Material.Neon
		look.part.Material = if charring and glowing then Enum.Material.SmoothPlastic else look.material
	end
	model.flag.Color = if wrecked then SURRENDER_COLOR else model.flagColor
	for _, puff in model.smoke do
		puff.Transparency = 1
	end
end

function TankModel.ApplyScheme(model: Model, scheme: TankPaint.Scheme)
	for _, look in model.looks do
		local role = look.role
		if role then
			look.color = TankPaint.RoleColor(scheme, role)
			look.material = TankPaint.RoleMaterial(scheme, role)
		end
	end
	model.barrelColor = scheme.barrel
	applyState(model, model.wrecked == true)
end

local function poseSmoke(model: Model, top: Vector3, now: number)
	for index, puff in model.smoke do
		local t = (now * SMOKE_RATE + index / SMOKE_PUFFS) % 1
		local drift = math.sin(now * 1.7 + index * 2) * 0.5
		puff.Position = top + Vector3.new(drift + t * 1.2, t * SMOKE_RISE, 0)
		puff.Size = Vector3.one * (SMOKE_SIZE_MIN + t * SMOKE_SIZE_GROW)
		puff.Transparency = SMOKE_START_TRANSPARENCY + (1 - SMOKE_START_TRANSPARENCY) * t
	end
end

-- Tilt follows the ground under the tracks; the barrel keeps its world angle so aim reads the same on a slope.
function TankModel.Pose(
	model: Model,
	base: Vector3,
	groundLeft: number,
	groundRight: number,
	angle: number,
	wrecked: boolean
)
	local size = TankConfig.BodySize
	local now = os.clock()
	local dt = math.clamp(now - model.lastTime, 0, 0.1)
	model.lastTime = now
	if model.wrecked ~= wrecked then
		applyState(model, wrecked)
	end

	local lastX = model.lastX or base.X
	local dx = base.X - lastX
	model.lastX = base.X
	if math.abs(dx) > MAX_WHEEL_STEP then
		dx = 0
	end
	model.spin -= dx / (WHEEL_SIZE / 2)
	local velocity = if dt > 0 then dx / dt else 0
	local leanTarget = math.clamp(-velocity * LEAN_PER_SPEED, -MAX_LEAN, MAX_LEAN)
	model.lean += (leanTarget - model.lean) * (1 - math.exp(-LEAN_RESPONSE * dt))

	local tilt = math.clamp(math.atan2(groundRight - groundLeft, size.X), -MAX_TILT, MAX_TILT)
	local facing = if angle > 90 then -1 else 1
	local bob = if wrecked then 0 else math.sin(now * BOB_SPEED + model.phase) * BOB_HEIGHT
	local pivot = base + Vector3.new(0, size.Y, 0)
	local root = CFrame.new(base) * CFrame.Angles(0, 0, tilt)
	local body = CFrame.new(base + Vector3.new(0, bob, 0)) * CFrame.Angles(0, 0, tilt)
	local dazed = if wrecked then -facing * DAZED_TILT else 0
	local head = CFrame.new(pivot + Vector3.new(0, bob, 0)) * CFrame.Angles(0, 0, tilt + dazed)
	for _, piece in model.pieces do
		local frame = if piece.frame == "root" then root elseif piece.frame == "body" then body else head
		piece.part.CFrame = frame * piece.offset
	end
	local spokeZ = size.Z / 2 + 0.42
	for _, spoke in model.spokes do
		spoke.part.CFrame = root * CFrame.new(spoke.x, TREAD_HEIGHT / 2, spokeZ) * CFrame.Angles(0, 0, model.spin)
	end

	local hatchTop = TURRET_SIZE.Y / 2 - 0.05
	local hatchPose = if wrecked
		then CFrame.new(facing * -0.9, hatchTop + 0.8, 0) * CFrame.Angles(0, 0, math.pi / 2 - facing * 0.9)
		else CFrame.new(0, hatchTop, 0) * CFrame.Angles(0, 0, math.pi / 2)
	model.hatch.CFrame = head * hatchPose

	local sway = model.lean + math.sin(now * SWAY_SPEED + model.phase) * SWAY_ANGLE
	if wrecked then
		sway = facing * 0.5
	end
	local mastBase = CFrame.new(-facing * ANTENNA_X, TREAD_HEIGHT + HULL_HEIGHT - 0.2, ANTENNA_Z)
	local mast = body * mastBase * CFrame.Angles(0, 0, sway)
	model.antenna.CFrame = mast * CFrame.new(0, ANTENNA_LENGTH / 2, 0)
	model.antennaTip.CFrame = mast * CFrame.new(0, ANTENNA_LENGTH, 0)
	local wave = math.sin(now * (if wrecked then WRECK_WAVE_SPEED else WAVE_SPEED) + model.phase) * WAVE_ANGLE
	model.flag.CFrame = mast
		* CFrame.new(0, ANTENNA_LENGTH - FLAG_SIZE.Y / 2 - 0.1, 0)
		* CFrame.Angles(0, wave, 0)
		* CFrame.new(-facing * FLAG_SIZE.X / 2, 0, 0)

	if wrecked then
		poseSmoke(model, pivot + Vector3.new(0, TURRET_SIZE.Y / 2 + 0.5, 0), now)
	else
		local blinking = (now + model.phase) % BLINK_PERIOD < BLINK_SECONDS
		if blinking ~= model.blinking then
			setBlink(model, blinking)
		end
		local look = math.rad(angle) - tilt
		local offset = Vector3.new(math.cos(look) * PUPIL_REACH.X, math.sin(look) * PUPIL_REACH.Y, 0)
		for index, pupil in model.pupils do
			local center = Vector3.new((index * 2 - 3) * EYE_X, EYE_Y, PUPIL_Z) + offset
			pupil.CFrame = head * CFrame.new(center)
			model.shines[index].CFrame = head * CFrame.new(center + Vector3.new(-0.09, 0.14, 0.12))
		end
	end

	local shown = if wrecked then (if angle > 90 then 180 - WRECK_DROOP else WRECK_DROOP) else angle
	local radians = math.rad(shown)
	local direction = Vector3.new(math.cos(radians), math.sin(radians), 0)
	local aim = CFrame.Angles(0, 0, radians)
	model.barrel.CFrame = CFrame.new(pivot + direction * (TankConfig.BarrelLength / 2)) * aim
	model.muzzle.CFrame = CFrame.new(pivot + direction * (TankConfig.BarrelLength - MUZZLE_SIZE.X / 2)) * aim
end

return TankModel
