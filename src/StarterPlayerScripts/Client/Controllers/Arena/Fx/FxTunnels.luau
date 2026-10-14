--!strict

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("./ArenaScale")
local FxArena = require("./FxArena")
local SceneryParts = require("./SceneryParts")

local TUNNEL = SceneryConfig.Fx.Tunnel
local SHEET = 0.05
local MIN_STEP = 0.05
-- A cylinder's axis is its X; a quarter turn about Y points it at the camera, so it draws as a disc.
local FACE_CAMERA = CFrame.Angles(0, math.pi / 2, 0)
local DISC: SceneryParts.Look = { shape = Enum.PartType.Cylinder }

-- Each layer is a flat band drawn over the ground's face, nearer the camera than the one before. `scale` is its share of
-- the tunnel's half-height, `pad` extra studs around it, `shift` how far it sits toward the tunnel's top (in half-heights).
type LayerSpec = { color: Color3, scale: number, pad: number, shift: number, low: boolean }
type Layer = { spec: LayerSpec, z: number, block: Part, joint: Part, start: Part? }
type Pebble = { part: Part, t: number, side: number, size: number }
type Segment = { a: Vector2, b: Vector2, radius: number, layers: { Layer }, pebbles: { Pebble } }

-- One projectile's tunnel, grown point by point as it moves.
export type Dig = { radius: number, last: Vector2, open: Segment?, generation: number }

local LAYERS: { LayerSpec } = {
	{ color = TUNNEL.OutlineColor, scale = 1, pad = TUNNEL.RimWidth + TUNNEL.OutlineWidth, shift = 0, low = true },
	{ color = TUNNEL.RimColor, scale = 1, pad = TUNNEL.RimWidth, shift = 0, low = true },
	{ color = TUNNEL.Color, scale = 1, pad = 0, shift = 0, low = true },
	{ color = TUNNEL.FloorColor, scale = TUNNEL.FloorScale, pad = 0, shift = -TUNNEL.FloorShift, low = false },
	{ color = TUNNEL.ShadowColor, scale = TUNNEL.ShadowScale, pad = 0, shift = TUNNEL.ShadowShift, low = false },
}

local FxTunnels = {}

local segments: { Segment } = {}
local parent: Folder? = nil
local generation = 0

local function disc(color: Color3, into: Folder): Part
	return SceneryParts.Part("TunnelJoint", Vector3.one * SHEET, color, CFrame.identity, into, DISC)
end

local function newLayer(spec: LayerSpec, z: number, first: boolean, into: Folder): Layer
	return {
		spec = spec,
		z = z,
		block = SceneryParts.Part("Tunnel", Vector3.one * SHEET, spec.color, CFrame.identity, into),
		joint = disc(spec.color, into),
		start = if first then disc(spec.color, into) else nil,
	}
end

-- The tunnel's cross-section at a point: its middle and half-height once its top is kept under the surface's crust,
-- so near the surface it narrows into a mouth instead of poking out of the ground.
local function section(point: Vector2, radius: number): (Vector2, number)
	local ceiling = Terrain.HeightAt(FxArena.heights, point.X) - TUNNEL.TopMargin
	local top = math.min(point.Y + radius, ceiling)
	local bottom = point.Y - radius
	local half = math.max((top - bottom) / 2, 0)
	return Vector2.new(point.X, (top + bottom) / 2), half
end

local function setDisc(part: Part, at: Vector2, z: number, size: number)
	part.Size = ArenaScale.Vector(Vector3.new(SHEET, size, size))
	part.CFrame = CFrame.new(ArenaScale.Out(FxArena.World(at.X, at.Y, z))) * FACE_CAMERA
	part.Transparency = if size > SHEET then 0 else 1
end

local function place(segment: Segment)
	local middleA, halfA = section(segment.a, segment.radius)
	local middleB, halfB = section(segment.b, segment.radius)
	local along = middleB - middleA
	local length = along.Magnitude
	local direction = if length > 1e-3 then along.Unit else Vector2.xAxis
	local up = Vector2.new(-direction.Y, direction.X)
	if up.Y < 0 then
		up = -up
	end
	local tilt = CFrame.Angles(0, 0, math.atan2(direction.Y, direction.X))
	local half = math.min(halfA, halfB)
	local pebbleZ = TUNNEL.Z + #LAYERS * TUNNEL.LayerGap
	for _, pebble in segment.pebbles do
		local at = middleA:Lerp(middleB, pebble.t) + up * pebble.side * (half + TUNNEL.RimWidth / 2)
		setDisc(pebble.part, at, pebbleZ, if half * 2 >= TUNNEL.MinThickness then pebble.size else 0)
	end
	for _, layer in segment.layers do
		local spec = layer.spec
		local function size(of: number): number
			return if of * 2 >= TUNNEL.MinThickness then (of * spec.scale + spec.pad) * 2 else 0
		end
		local function offset(of: number): Vector2
			return up * spec.shift * of
		end
		local width = size(half)
		local middle = (middleA + middleB) / 2 + offset(half)
		layer.block.Size = ArenaScale.Vector(Vector3.new(math.max(length, SHEET), math.max(width, SHEET), SHEET))
		layer.block.CFrame = CFrame.new(ArenaScale.Out(FxArena.World(middle.X, middle.Y, layer.z))) * tilt
		layer.block.Transparency = if width > SHEET and length > SHEET then 0 else 1
		setDisc(layer.joint, middleB + offset(halfB), layer.z, size(halfB))
		local start = layer.start
		if start then
			setDisc(start, middleA + offset(halfA), layer.z, size(halfA))
		end
	end
end

local function destroy(segment: Segment)
	for _, layer in segment.layers do
		layer.block:Destroy()
		layer.joint:Destroy()
		if layer.start then
			layer.start:Destroy()
		end
	end
	for _, pebble in segment.pebbles do
		pebble.part:Destroy()
	end
end

-- Seeded by where the piece starts, so the pebbles stay put when the tunnel is re-trimmed.
local function newPebbles(from: Vector2, into: Folder): { Pebble }
	if FxArena.quality.low then
		return {}
	end
	local rng = Random.new(math.floor(from.X * 131 + from.Y * 17))
	local pebbles = {}
	for _ = 1, TUNNEL.PebblesPerSegment do
		local color = TUNNEL.PebbleColors[rng:NextInteger(1, #TUNNEL.PebbleColors)]
		table.insert(pebbles, {
			part = disc(color, into),
			t = rng:NextNumber(),
			side = if rng:NextNumber() < 0.5 then -1 else 1,
			size = rng:NextNumber(TUNNEL.PebbleMin, TUNNEL.PebbleMax),
		})
	end
	return pebbles
end

local function newSegment(from: Vector2, to: Vector2, radius: number, first: boolean, into: Folder): Segment
	local layers = {}
	for index, spec in LAYERS do
		if spec.low or not FxArena.quality.low then
			table.insert(layers, newLayer(spec, TUNNEL.Z + (index - 1) * TUNNEL.LayerGap, first, into))
		end
	end
	local segment: Segment = { a = from, b = to, radius = radius, layers = layers, pebbles = newPebbles(from, into) }
	table.insert(segments, segment)
	while #segments > TUNNEL.MaxSegments do
		destroy(table.remove(segments, 1) :: Segment)
	end
	place(segment)
	return segment
end

function FxTunnels.Reset(folder: Folder?)
	for _, segment in segments do
		destroy(segment)
	end
	table.clear(segments)
	parent = folder
	generation += 1
end

-- `x`, `y` are arena coordinates, where the projectile goes underground.
function FxTunnels.Start(x: number, y: number, radius: number): Dig
	return { radius = radius, last = Vector2.new(x, y), open = nil, generation = generation }
end

function FxTunnels.Grow(dig: Dig, x: number, y: number)
	local into = parent
	if not into or dig.generation ~= generation then
		return
	end
	local point = Vector2.new(x, y)
	local open = dig.open
	if open and (point - open.a).Magnitude <= TUNNEL.SegmentLength then
		open.b = point
		place(open)
		return
	end
	local from = if open then open.b else dig.last
	if (point - from).Magnitude < MIN_STEP then
		return
	end
	dig.open = newSegment(from, point, dig.radius, open == nil, into)
end

-- The ground changed: tunnel bands now above the surface (or too close under it) narrow or hide.
function FxTunnels.Reclip()
	for _, segment in segments do
		place(segment)
	end
end

-- Arena z for a body of this size travelling inside a tunnel, so all of it sits in front of the tunnel's bands.
function FxTunnels.BodyZ(body: Model): number
	local extents = ArenaScale.Unvector(body:GetExtentsSize())
	local front = TUNNEL.Z + #LAYERS * TUNNEL.LayerGap
	return front + TUNNEL.BodyGap + math.max(extents.X, extents.Y, extents.Z) / 2
end

return FxTunnels
