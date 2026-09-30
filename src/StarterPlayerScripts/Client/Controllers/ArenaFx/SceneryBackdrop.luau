--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local FxMover = require(script.Parent.FxMover)
local SceneryContext = require(script.Parent.SceneryContext)
local SceneryParts = require(script.Parent.SceneryParts)
local SceneryView = require(script.Parent.SceneryView)

local SCENERY = SceneryConfig.Scenery
local PLANET = SCENERY.Planet
local OCEAN = SCENERY.Ocean
local ISLANDS = SCENERY.Islands
local RIDGE_BOTTOM = SCENERY.Ridges.Bottom
local TAU = math.pi * 2
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local NEON = Enum.Material.Neon
local FACE_CAMERA = CFrame.Angles(0, math.pi / 2, 0)
local SHEET = 1
local ISLAND_REACH = 16
local BOAT_REACH = 5

type Rigged = { part: BasePart, offset: CFrame }
type Floater = { rig: { Rigged }, x: number, y: number, z: number, phase: number, speed: number, reach: number }

local SceneryBackdrop = {}

local floaters: { Floater } = {}
local glints: { { part: BasePart, x: number, phase: number } } = {}
local origin = Vector3.zero
local wrapLow = 0
local wrapHigh = 0

local function disc(
	name: string,
	diameter: number,
	color: Color3,
	position: Vector3,
	parent: Instance,
	look: SceneryParts.Look?
): Part
	local merged: SceneryParts.Look = {
		shape = Enum.PartType.Cylinder,
		material = if look then look.material else nil,
		transparency = if look then look.transparency else nil,
	}
	local size = Vector3.new(SHEET, diameter, diameter)
	return SceneryParts.Part(name, size, color, CFrame.new(position) * FACE_CAMERA, parent, merged)
end

local function buildPlanet(context: SceneryContext.Context, folder: Folder)
	local theme, rng = context.theme, context.rng
	local diameter = PLANET.Diameter
	local x = context.width * rng:NextNumber(0.25, 0.75)
	local center = SceneryContext.World(context, x, PLANET.Height, -PLANET.Depth)
	disc("Halo", diameter * 1.18, theme.accentLight, center - Vector3.new(0, 0, 2), folder, {
		material = NEON,
		transparency = 0.82,
	})
	local ring = theme.accentLight:Lerp(WHITE, 0.3)
	local tiltRing = CFrame.new(center - Vector3.new(0, 0, 1)) * CFrame.Angles(0, 0, 0.18)
	SceneryParts.Blob("RingBack", Vector3.new(diameter * 1.9, diameter * 0.3, SHEET), ring, tiltRing, folder)
	disc("Body", diameter, theme.accent, center, folder)
	local lit = center + Vector3.new(-0.08, 0.08, 0) * diameter + Vector3.new(0, 0, 0.6)
	disc("Light", diameter * 0.75, theme.accent:Lerp(theme.accentLight, 0.35), lit, folder)
	for index, height in { 0.22, -0.02, -0.26 } do
		local chord = math.sqrt(0.25 - height * height) * 2 * diameter * 0.86
		local bandAt = CFrame.new(center + Vector3.new(0, height * diameter, 1 + index * 0.1))
		local color = if index == 2 then theme.accentLight else theme.accent:Lerp(BLACK, 0.18)
		SceneryParts.Blob("Band", Vector3.new(chord, diameter * 0.07, SHEET), color, bandAt, folder)
	end
	local front = CFrame.new(center + Vector3.new(0, -diameter * 0.05, 2)) * CFrame.Angles(0, 0, 0.18)
	SceneryParts.Blob("RingFront", Vector3.new(diameter * 1.9, diameter * 0.06, SHEET), ring, front, folder)
	local moonAt = center + Vector3.new(diameter * rng:NextNumber(0.75, 1.1), diameter * 0.35, 3)
	disc("Moon", PLANET.MoonDiameter, theme.grass, moonAt, folder)
end

local function buildSea(context: SceneryContext.Context, folder: Folder)
	local theme, rng = context.theme, context.rng
	local span = context.width + SCENERY.Overhang * 2
	local height = OCEAN.Horizon - RIDGE_BOTTOM
	local seaAt = SceneryContext.World(context, context.width / 2, RIDGE_BOTTOM + height / 2, -OCEAN.Depth)
	local sea = SceneryParts.Part("Sea", Vector3.new(span, height, SHEET), theme.accent, CFrame.new(seaAt), folder)
	SceneryParts.Gradient(sea, Enum.NormalId.Back, {
		ColorSequenceKeypoint.new(0, theme.accentLight),
		ColorSequenceKeypoint.new(0.06, theme.accent:Lerp(theme.accentLight, 0.4)),
		ColorSequenceKeypoint.new(0.35, theme.accent),
		ColorSequenceKeypoint.new(1, theme.accent:Lerp(BLACK, 0.25)),
	})
	local lineAt = SceneryContext.World(context, context.width / 2, OCEAN.Horizon, -OCEAN.Depth + 0.8)
	SceneryParts.Part("Horizon", Vector3.new(span, 0.8, 0.2), theme.accentLight, CFrame.new(lineAt), folder, {
		transparency = 0.2,
	})
	for _ = 1, OCEAN.Glints do
		local x = rng:NextNumber(0, context.width)
		local y = OCEAN.Horizon - rng:NextNumber(2, 22)
		local at = SceneryContext.World(context, x, y, -OCEAN.Depth + 1)
		local size = Vector3.new(rng:NextNumber(3, 7), 0.4, 0.2)
		local look: SceneryParts.Look = { material = NEON, transparency = 0.4 }
		local part = SceneryParts.Part("Glint", size, WHITE, CFrame.new(at), folder, look)
		table.insert(glints, { part = part, x = x, phase = rng:NextNumber(0, TAU) })
	end
end

local function buildIsle(context: SceneryContext.Context, folder: Folder)
	local theme, rng = context.theme, context.rng
	local x = rng:NextNumber(0, context.width)
	local scale = rng:NextNumber(0.8, 1.4)
	local z = -OCEAN.Depth - 2
	local shade = theme.ridges[#theme.ridges]:Lerp(theme.skyBottom, 0.35)
	local at = SceneryContext.World(context, x, OCEAN.Horizon, z)
	SceneryParts.Blob("Isle", Vector3.new(34, 12, SHEET) * scale, shade, CFrame.new(at), folder)
	if theme.decor[1] ~= "palm" then
		return
	end
	local trunkAt = CFrame.new(at + Vector3.new(2, 8, 0) * scale) * CFrame.Angles(0, 0, -0.2)
	SceneryParts.Part("Palm", Vector3.new(0.9, 9, 0.5) * scale, shade:Lerp(BLACK, 0.2), trunkAt, folder)
	for _, angle in { 0.3, -0.25, math.pi - 0.3, math.pi + 0.25 } do
		local reach = Vector3.new(math.cos(angle), math.sin(angle), 0) * 2.4
		local tip = at + (Vector3.new(3, 12.4, 0) + reach) * scale
		local frame = CFrame.new(tip) * CFrame.Angles(0, 0, angle)
		SceneryParts.Blob("Frond", Vector3.new(5.5, 1, 0.5) * scale, shade:Lerp(BLACK, 0.3), frame, folder)
	end
end

local function rig(floater: Floater, part: BasePart, offset: CFrame)
	table.insert(floater.rig, { part = part, offset = offset })
end

local function buildBoat(context: SceneryContext.Context, folder: Folder)
	local rng = context.rng
	local boat: Floater = {
		rig = {},
		x = rng:NextNumber(0, context.width),
		y = OCEAN.Horizon - 6,
		z = -OCEAN.Depth + 1.5,
		phase = rng:NextNumber(0, TAU),
		speed = OCEAN.BoatSpeed * (if rng:NextNumber() < 0.5 then -1 else 1),
		reach = BOAT_REACH,
	}
	local hidden = CFrame.new(origin)
	local hull = SceneryParts.Part("Hull", Vector3.new(7, 1.4, 0.4), context.theme.trunk, hidden, folder)
	local sail = SceneryParts.Wedge("Sail", Vector3.new(0.3, 6, 4), WHITE, hidden, folder)
	rig(boat, hull, CFrame.new())
	rig(boat, sail, CFrame.new(0.6, 3.7, 0) * CFrame.Angles(0, math.pi / 2, 0))
	table.insert(floaters, boat)
end

local function buildFloatingIsland(context: SceneryContext.Context, folder: Folder)
	local theme, rng = context.theme, context.rng
	local s = rng:NextNumber(ISLANDS.ScaleMin, ISLANDS.ScaleMax)
	local island: Floater = {
		rig = {},
		x = rng:NextNumber(-SCENERY.Overhang / 2, context.width + SCENERY.Overhang / 2),
		y = rng:NextNumber(ISLANDS.HeightMin, ISLANDS.HeightMax),
		z = -rng:NextNumber(ISLANDS.DepthMin, ISLANDS.DepthMax),
		phase = rng:NextNumber(0, TAU),
		speed = 0,
		reach = ISLAND_REACH * s,
	}
	local hidden = CFrame.new(origin)
	local model = SceneryParts.Model("FloatingIsland", folder)
	local rock = SceneryParts.Blob("Rock", Vector3.new(20, 12, SHEET) * s, theme.accent, hidden, model)
	rig(island, rock, CFrame.new(0, -4 * s, 0))
	local spike = SceneryParts.Part("Spike", Vector3.new(9, 9, SHEET) * s, theme.accent:Lerp(BLACK, 0.2), hidden, model)
	rig(island, spike, CFrame.new(0, -8 * s, -0.2) * CFrame.Angles(0, 0, math.pi / 4))
	local top = SceneryParts.Blob("Grass", Vector3.new(23, 4, SHEET) * s, theme.accentLight, hidden, model)
	rig(island, top, CFrame.new(0, 0, 0.2))
	local trunk = SceneryParts.Part("Trunk", Vector3.new(0.8, 3.4, 0.3) * s, theme.trunk, hidden, model)
	rig(island, trunk, CFrame.new(-4 * s, 2.4 * s, 0.1))
	local canopy = theme.leaf[rng:NextInteger(1, #theme.leaf)]
	local crown = SceneryParts.Blob("Canopy", Vector3.new(5, 4, SHEET) * s, canopy, hidden, model)
	rig(island, crown, CFrame.new(-4 * s, 5 * s, 0.3))
	if rng:NextNumber() < 0.5 then
		local fall = SceneryParts.Part("Waterfall", Vector3.new(1.6, 14, 0.2) * s, WHITE, hidden, model, {
			transparency = 0.45,
		})
		rig(island, fall, CFrame.new(7 * s, -7 * s, 0.4))
	end
	table.insert(floaters, island)
end

local function place(floater: Floater, clock: number)
	local bob = math.sin(clock * ISLANDS.BobSpeed + floater.phase) * ISLANDS.Bob
	local center = CFrame.new(origin + Vector3.new(floater.x, floater.y + bob, floater.z))
	for _, piece in floater.rig do
		FxMover.Queue(piece.part, center * piece.offset)
	end
end

function SceneryBackdrop.Build(context: SceneryContext.Context)
	origin = context.origin
	wrapLow, wrapHigh = -SCENERY.Overhang, context.width + SCENERY.Overhang
	local kind = context.theme.backdrop
	local folder = SceneryParts.Folder("Backdrop", context.root)
	if kind == "space" then
		buildPlanet(context, folder)
	elseif kind == "ocean" then
		buildSea(context, folder)
		for _ = 1, OCEAN.Islands do
			buildIsle(context, folder)
		end
		buildBoat(context, folder)
	elseif kind == "islands" then
		for _ = 1, ISLANDS.Count do
			buildFloatingIsland(context, folder)
		end
	end
	for _, floater in floaters do
		place(floater, 0)
	end
end

function SceneryBackdrop.Step(clock: number, dt: number)
	for _, floater in floaters do
		local before = floater.x
		if floater.speed ~= 0 then
			floater.x = SceneryContext.Wrap(floater.x + floater.speed * dt, wrapLow, wrapHigh)
		end
		local reach = floater.reach
		if SceneryView.Sees(floater.x, floater.z, reach) or SceneryView.Sees(before, floater.z, reach) then
			place(floater, clock)
		end
	end
	for _, glint in glints do
		if SceneryView.Sees(glint.x, -OCEAN.Depth, 0) then
			glint.part.Transparency = 0.35 + 0.6 * (0.5 + 0.5 * math.sin(clock * 1.7 + glint.phase))
		end
	end
end

function SceneryBackdrop.Clear()
	table.clear(floaters)
	table.clear(glints)
end

return SceneryBackdrop
