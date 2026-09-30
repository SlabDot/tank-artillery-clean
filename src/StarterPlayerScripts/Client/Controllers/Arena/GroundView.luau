--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local ArenaContext = require(script.Parent:WaitForChild("ArenaContext"))

local DIRT_COLOR = Color3.fromRGB(122, 90, 62)
local DIRT_BEDROCK_BLEND = 0.35
local DUG_SHADE = 0.12
local DUG_EDGE_SHADE = 0.3
local EDGE_SHADE = 0.3
local EDGE_BAND = 0.6
local GRASS_BAND = 2.6
local DEEP_BAND = 14
local BAND_OVERLAP = 0.4
local SEAM_OVERLAP = 0.03
local GROUND_SHEET = 0.12
local GROUND_FRONT_Z = 4.7
local LAYER_STEP = 0.35
local FLAT_EPSILON = 0.01
local ROCK_DIRT_BLEND = 0.3
local ROCK_SHADE = 0.25
local ROCK_DEPTH = 320
local STRATA = { { height = 16, shade = 0 }, { height = 28, shade = 0.12 }, { height = 44, shade = 0.05 } }
local STRATA_DARKEN = 0.18
local STONE_COUNT = 48
local STONE_SIZE = NumberRange.new(1.5, 6)
local STONE_SHADE = NumberRange.new(-0.12, 0.18)

type Piece = { body: Part?, slope: WedgePart?, color: Color3 }
type Layer = { offset: number, depth: number?, z: number, dug: Color3?, folder: Folder, pieces: { Piece } }
type Painted = { a: number, b: number, before: number?, after: number? }

local GroundView = {}

local layers: { Layer } = {}
local painted: { [number]: Painted } = {}

local function segmentCount(): number
	return ArenaConfig.Columns + 1
end

-- The ground is the same polyline Terrain.HeightAt samples: flat ends at the map edges, then one
-- point per column centre. Segment k joins point k and k + 1, so column c touches segments c and c + 1.
local function surfacePoint(index: number): Vector2
	local heights = ArenaContext.heights
	local count = ArenaConfig.Columns
	if index <= 1 then
		return Vector2.new(0, heights[1])
	elseif index >= count + 2 then
		return Vector2.new(Terrain.Width(), heights[count])
	end
	return Vector2.new(Terrain.ColumnCenter(index - 1), heights[index - 1])
end

local function heightJustPast(point: Vector2, toward: Vector2?): number?
	if not toward or toward.X == point.X then
		return nil
	end
	return point.Y + (toward.Y - point.Y) * SEAM_OVERLAP / math.abs(toward.X - point.X)
end

local function makeWedge(color: Color3, parent: Instance): WedgePart
	local wedge = Instance.new("WedgePart")
	wedge.Anchored = true
	wedge.CanCollide = false
	wedge.CanQuery = false
	wedge.CanTouch = false
	wedge.CastShadow = false
	wedge.Material = Enum.Material.SmoothPlastic
	wedge.Color = color
	wedge.Parent = parent
	return wedge
end

local function bodyFor(piece: Piece, layer: Layer, index: number): Part
	local body = piece.body
	if body then
		return body
	end
	local created = ArenaContext.MakePart(Vector3.one, piece.color, layer.folder)
	created.Name = `Span_{index}`
	piece.body = created
	return created
end

local function slopeFor(piece: Piece, layer: Layer, index: number): WedgePart
	local slope = piece.slope
	if slope then
		return slope
	end
	local created = makeWedge(piece.color, layer.folder)
	created.Name = `Slope_{index}`
	piece.slope = created
	return created
end

-- Parts are only created once a span first needs them, so flat spans get no wedge and bands that sit
-- wholly below the water line get no parts at all. Pieces overlap their neighbours by a hair so no
-- background shows through rounding cracks. A body only reaches into the next span where that span's
-- surface stays above it, so the overlap never pokes out.
local function paintPiece(index: number, layer: Layer, a: Vector2, b: Vector2, leftY: number?, rightY: number?)
	local piece = layer.pieces[index]
	local origin = ArenaContext.origin
	local run = b.X - a.X
	local low, high = math.min(a.Y, b.Y), math.max(a.Y, b.Y)
	local depth = layer.depth
	local bottom = if depth then math.max(0, low - depth - BAND_OVERLAP) else 0

	if low > bottom then
		local body = bodyFor(piece, layer, index)
		local left = if leftY and leftY >= low then SEAM_OVERLAP else 0
		local right = if rightY and rightY >= low then SEAM_OVERLAP else 0
		local width = run + left + right
		body.Transparency = 0
		body.Size = Vector3.new(width, low - bottom, GROUND_SHEET)
		body.Position = origin + Vector3.new(a.X - left + width / 2, (low + bottom) / 2, layer.z)
	elseif piece.body then
		piece.body.Transparency = 1
	end

	if high - low >= FLAT_EPSILON and high > 0 then
		local slope = slopeFor(piece, layer, index)
		local base = low - SEAM_OVERLAP
		local rise = high - base
		-- A wedge's tall face is its local +Z; point that at the higher end, with local Y up.
		local depthAxis = if b.Y > a.Y then Vector3.new(0, 0, -1) else Vector3.new(0, 0, 1)
		slope.Transparency = 0
		slope.Size = Vector3.new(GROUND_SHEET, rise, run)
		slope.CFrame =
			CFrame.fromMatrix(origin + Vector3.new((a.X + b.X) / 2, base + rise / 2, layer.z), depthAxis, Vector3.yAxis)
	elseif piece.slope then
		piece.slope.Transparency = 1
	end
end

local function isUnchanged(index: number, a: Vector2, b: Vector2, before: Vector2?, after: Vector2?): boolean
	local last = painted[index]
	local beforeY = if before then before.Y else nil
	local afterY = if after then after.Y else nil
	if last and last.a == a.Y and last.b == b.Y and last.before == beforeY and last.after == afterY then
		return true
	end
	painted[index] = { a = a.Y, b = b.Y, before = beforeY, after = afterY }
	return false
end

local function paintSegment(index: number)
	if index < 1 or index > segmentCount() then
		return
	end
	local a, b = surfacePoint(index), surfacePoint(index + 1)
	local before = if index > 1 then surfacePoint(index - 1) else nil
	local after = if index + 2 <= ArenaConfig.Columns + 2 then surfacePoint(index + 2) else nil
	if isUnchanged(index, a, b, before, after) then
		return
	end
	local leftY, rightY = heightJustPast(a, before), heightJustPast(b, after)
	for _, layer in layers do
		local drop = Vector2.new(0, layer.offset)
		local shiftedLeft = if leftY then leftY - layer.offset else nil
		local shiftedRight = if rightY then rightY - layer.offset else nil
		paintPiece(index, layer, a - drop, b - drop, shiftedLeft, shiftedRight)
	end
end

local function markDug(index: number)
	for _, layer in layers do
		local piece = layer.pieces[index]
		local dug = layer.dug
		if not piece or not dug or piece.color == dug then
			continue
		end
		piece.color = dug
		if piece.body then
			piece.body.Color = dug
		end
		if piece.slope then
			piece.slope.Color = dug
		end
	end
end

local function shadeBy(color: Color3, amount: number): Color3
	local target = if amount < 0 then Color3.new(1, 1, 1) else Color3.new(0, 0, 0)
	return color:Lerp(target, math.abs(amount))
end

-- Solid rock under the playfield, darkening in strata with depth, dotted with embedded stones. Ground can
-- never be dug below ArenaConfig.MinHeight, so nothing here ever needs repainting.
local function buildBedrock(ground: Folder, rockColor: Color3, seed: number)
	local folder = ArenaContext.MakeFolder("Bedrock", ground)
	local origin = ArenaContext.origin
	local width = Terrain.Width()
	local z = GROUND_FRONT_Z
	local top = 0
	for index = 1, #STRATA + 1 do
		local layer = STRATA[index]
		local height = if layer then layer.height else ROCK_DEPTH + top
		local shade = if layer then layer.shade else STRATA_DARKEN
		local color = shadeBy(rockColor, shade + (index - 1) * STRATA_DARKEN / #STRATA)
		local slab = ArenaContext.MakePart(Vector3.new(width, height, GROUND_SHEET), color, folder)
		slab.Name = `Stratum_{index}`
		slab.Position = origin + Vector3.new(width / 2, top - height / 2, z)
		top -= height
	end

	local rng = Random.new(seed)
	for index = 1, STONE_COUNT do
		local size = rng:NextNumber(STONE_SIZE.Min, STONE_SIZE.Max)
		local color = shadeBy(rockColor, rng:NextNumber(STONE_SHADE.Min, STONE_SHADE.Max))
		local stone = ArenaContext.MakePart(Vector3.new(size * rng:NextNumber(1, 1.8), size, 0.1), color, folder)
		stone.Name = `Stone_{index}`
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = stone
		local x = rng:NextNumber(size, width - size)
		local y = -rng:NextNumber(size + 2, ROCK_DEPTH * 0.6)
		stone.CFrame = CFrame.new(origin + Vector3.new(x, y, z + GROUND_SHEET))
			* CFrame.Angles(0, 0, rng:NextNumber(-0.5, 0.5))
	end
end

-- Paper-thin flat sheets in front of the tanks, deepest band nearest the camera, so each band covers the one
-- above it below its own top line. Only the front faces are ever seen, so the ground reads as flat 2D art.
-- Each band but the last stops a little under the next band's top line, which keeps the overlap (and any
-- depth fighting at far zoom) to a thin strip.
function GroundView.Build(container: Instance, seed: number)
	local themes = SceneryConfig.Themes
	-- Same pick as ArenaSceneryController so the ground matches the backdrop.
	local theme = themes[seed % #themes + 1]
	local grassColor, dirtColor = theme.tuft, DIRT_COLOR:Lerp(theme.bedrock, DIRT_BEDROCK_BLEND)
	local white, black = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
	local rockColor = theme.rock:Lerp(dirtColor, ROCK_DIRT_BLEND):Lerp(black, ROCK_SHADE)
	local bands = {
		{
			name = "GrassEdge",
			offset = 0,
			color = grassColor:Lerp(white, EDGE_SHADE),
			dug = dirtColor:Lerp(white, DUG_EDGE_SHADE),
		},
		{ name = "Grass", offset = EDGE_BAND, color = grassColor, dug = dirtColor:Lerp(white, DUG_SHADE) },
		{ name = "Dirt", offset = GRASS_BAND, color = dirtColor },
		{ name = "Deep", offset = DEEP_BAND, color = rockColor },
	}
	local ground = ArenaContext.MakeFolder("Ground", container)
	for order, band in bands do
		local following = bands[order + 1]
		local layer: Layer = {
			offset = band.offset,
			depth = if following then following.offset - band.offset else nil,
			z = GROUND_FRONT_Z - (#bands - order) * LAYER_STEP,
			dug = band.dug,
			folder = ArenaContext.MakeFolder(band.name, ground),
			pieces = {},
		}
		for index = 1, segmentCount() do
			layer.pieces[index] = { color = band.color }
		end
		layers[order] = layer
	end
	for index = 1, segmentCount() do
		paintSegment(index)
	end
	buildBedrock(ground, rockColor, seed)
end

function GroundView.Dig(first: number, last: number)
	for index = first, last + 1 do
		markDug(index)
		paintSegment(index)
	end
end

function GroundView.Reset()
	table.clear(layers)
	table.clear(painted)
end

return GroundView
