--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local ArenaContext = require(script.Parent:WaitForChild("ArenaContext"))

local GROUND = SceneryConfig.Scenery.Ground
local SAG_ALLOWANCE = GROUND.GrassBand / 2
local SMOOTHING = math.max(1, GROUND.Smoothing)
local WHITE = Color3.new(1, 1, 1)
local BAND_OVERLAP = 0.4
local SEAM_OVERLAP = 0.03
local GROUND_SHEET = 0.12
local GROUND_FRONT_Z = 4.7
local LAYER_STEP = 0.35
local FLAT_EPSILON = 0.01
local ROCK_DEPTH = 320
local FRINGE_Z = GROUND_FRONT_Z + 0.05
local CAP_Z = GROUND_FRONT_Z + 0.1
local CAP_OVERLAP = 0.12
local FACE_CAMERA = CFrame.Angles(0, math.pi / 2, 0)

type Piece = { body: Part?, slope: WedgePart?, color: Color3 }
type Layer = {
	offset: number,
	depth: number?,
	z: number,
	stride: number,
	dug: Color3?,
	folder: Folder,
	pieces: { Piece },
}
type Band = { name: string, offset: number, color: Color3, dug: Color3?, stride: number, toFloor: boolean }
type Scallop = { part: Part, x: number }
type Cap = { part: Part, gui: SurfaceGui, label: ImageLabel }

local GroundView = {}

local layers: { Layer } = {}
local scallops: { Scallop } = {}
local caps: { Cap } = {}
local capSpec: SceneryConfig.GrassCap? = nil

local function lastColumnPoint(): number
	return ArenaConfig.Columns + 2
end

local function lastPoint(): number
	return (lastColumnPoint() - 1) * SMOOTHING + 1
end

-- The polyline Terrain.HeightAt samples: flat ends at the map edges, then one point per column centre.
-- Segment k joins point k and k + 1, so column c touches segments c and c + 1.
local function columnPoint(index: number): Vector2
	local heights = ArenaContext.heights
	local count = ArenaConfig.Columns
	if index <= 1 then
		return Vector2.new(0, heights[1])
	elseif index >= count + 2 then
		return Vector2.new(Terrain.Width(), heights[count])
	end
	return Vector2.new(Terrain.ColumnCenter(index - 1), heights[index - 1])
end

local function columnSlope(index: number): number
	local a, b = columnPoint(index), columnPoint(index + 1)
	return (b.Y - a.Y) / (b.X - a.X)
end

-- Fritsch-Butland tangents keep the curve monotone between column points, so it never overshoots a
-- cliff or bulges above a flat spawn pad, and tanks (which stand on the straight polyline) stay flush.
local function columnTangent(index: number): number
	if index <= 1 or index >= lastColumnPoint() then
		return 0
	end
	local before, after = columnSlope(index - 1), columnSlope(index)
	if before * after <= 0 then
		return 0
	end
	local left = columnPoint(index).X - columnPoint(index - 1).X
	local right = columnPoint(index + 1).X - columnPoint(index).X
	return 3 * (left + right) / ((2 * right + left) / before + (right + 2 * left) / after)
end

-- The drawn surface: SMOOTHING points per column segment along a monotone cubic through the column points.
local function surfacePoint(index: number): Vector2
	local column = (index - 1) // SMOOTHING + 1
	local step = (index - 1) % SMOOTHING
	local a = columnPoint(column)
	if step == 0 or column >= lastColumnPoint() then
		return a
	end
	local b = columnPoint(column + 1)
	local t = step / SMOOTHING
	local run = b.X - a.X
	local t2, t3 = t * t, t * t * t
	local y = (2 * t3 - 3 * t2 + 1) * a.Y
		+ (t3 - 2 * t2 + t) * run * columnTangent(column)
		+ (-2 * t3 + 3 * t2) * b.Y
		+ (t3 - t2) * run * columnTangent(column + 1)
	return Vector2.new(a.X + run * t, y)
end

local function pointCount(layer: Layer): number
	return math.ceil((lastPoint() - 1) / layer.stride) + 1
end

local function fineIndex(layer: Layer, index: number): number
	return math.min(1 + (index - 1) * layer.stride, lastPoint())
end

local function sag(layer: Layer, index: number): number
	if index < 1 or index >= pointCount(layer) then
		return 0
	end
	local first, last = fineIndex(layer, index), fineIndex(layer, index + 1)
	local a, b = surfacePoint(first), surfacePoint(last)
	local worst = 0
	for fine = first + 1, last - 1 do
		local point = surfacePoint(fine)
		local chord = a.Y + (b.Y - a.Y) * (point.X - a.X) / (b.X - a.X)
		worst = math.max(worst, chord - point.Y)
	end
	return worst
end

-- Soil bands skip columns to cut their parts. Where the skipped ground dips, each kept point is lowered by
-- the worst sag of its two chords beyond half the grass band, so soil may thin the grass but never pokes
-- above it into the sky.
local function layerPoint(layer: Layer, index: number): Vector2
	local point = surfacePoint(fineIndex(layer, index))
	if layer.stride <= 1 then
		return point
	end
	local worst = math.max(sag(layer, index - 1), sag(layer, index))
	return point - Vector2.new(0, math.max(0, worst - SAG_ALLOWANCE))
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

-- Parts are only created once a span first needs them, so flat spans get no wedge. Pieces overlap their
-- neighbours by a hair so no background shows through rounding cracks. A body only reaches into the next
-- span where that span's surface stays above it, so the overlap never pokes out.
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

local function paintSegment(layer: Layer, index: number)
	if index < 1 or index >= pointCount(layer) then
		return
	end
	local a, b = layerPoint(layer, index), layerPoint(layer, index + 1)
	local before = if index > 1 then layerPoint(layer, index - 1) else nil
	local after = if index + 2 <= pointCount(layer) then layerPoint(layer, index + 2) else nil
	local drop = Vector2.new(0, layer.offset)
	local leftY, rightY = heightJustPast(a, before), heightJustPast(b, after)
	local shiftedLeft = if leftY then leftY - layer.offset else nil
	local shiftedRight = if rightY then rightY - layer.offset else nil
	paintPiece(index, layer, a - drop, b - drop, shiftedLeft, shiftedRight)
end

local function segmentOf(layer: Layer, fine: number): number
	return (fine - 1) // layer.stride + 1
end

local function markDug(layer: Layer, index: number)
	local piece = layer.pieces[index]
	local dug = layer.dug
	if not piece or not dug or piece.color == dug then
		return
	end
	piece.color = dug
	if piece.body then
		piece.body.Color = dug
	end
	if piece.slope then
		piece.slope.Color = dug
	end
end

-- Flat, full-width strata under the playfield. Ground can never be dug below ArenaConfig.MinHeight,
-- so nothing here ever needs repainting.
local function buildBedrock(ground: Folder, rock: { SceneryConfig.Stratum })
	local folder = ArenaContext.MakeFolder("Bedrock", ground)
	local origin = ArenaContext.origin
	local width = Terrain.Width()
	local top = 0
	for index, stratum in rock do
		local height = if index < #rock then stratum.thickness else ROCK_DEPTH + top
		local slab = ArenaContext.MakePart(Vector3.new(width, height, GROUND_SHEET), stratum.color, folder)
		slab.Name = `Stratum_{index}`
		slab.Position = origin + Vector3.new(width / 2, top - height / 2, GROUND_FRONT_Z)
		top -= height
	end
end

local function bandsFor(theme: SceneryConfig.Theme): { Band }
	local soil = theme.soil
	local topSoil = theme.dug or soil[1].color
	local bands: { Band } = {
		{
			name = "GrassEdge",
			offset = 0,
			color = theme.grassEdge,
			dug = topSoil:Lerp(WHITE, GROUND.DugEdgeLighten),
			stride = GROUND.SurfaceStride,
			toFloor = false,
		},
		{
			name = "Grass",
			offset = GROUND.EdgeBand,
			color = theme.grass,
			dug = topSoil:Lerp(WHITE, GROUND.DugGrassLighten),
			stride = GROUND.SurfaceStride,
			toFloor = true,
		},
	}
	local offset = GROUND.EdgeBand + GROUND.GrassBand
	for index, stratum in soil do
		table.insert(bands, {
			name = `Soil_{index}`,
			offset = offset,
			color = stratum.color,
			stride = GROUND.SoilStride,
			toFloor = index == #soil,
		})
		offset += stratum.thickness
	end
	return bands
end

local function placeScallop(scallop: Scallop)
	local y = Terrain.HeightAt(ArenaContext.heights, scallop.x) - GROUND.EdgeBand - GROUND.GrassBand
	scallop.part.CFrame = CFrame.new(ArenaContext.origin + Vector3.new(scallop.x, y, FRINGE_Z)) * FACE_CAMERA
end

-- Round discs along the bottom of the grass, half hanging into the soil, give the art's scalloped grass edge.
local function buildFringe(ground: Folder, color: Color3)
	local folder = ArenaContext.MakeFolder("Fringe", ground)
	local size = Vector3.new(GROUND_SHEET, GROUND.FringeSize, GROUND.FringeSize)
	for x = GROUND.FringeSpacing / 2, Terrain.Width(), GROUND.FringeSpacing do
		local part = ArenaContext.MakePart(size, color, folder)
		part.Name = "Scallop"
		part.Shape = Enum.PartType.Cylinder
		local scallop = { part = part, x = x }
		placeScallop(scallop)
		table.insert(scallops, scallop)
	end
end

-- One card of the painted grass strip per drawn grass span, tilted to the span. The texture is picked by x, so
-- neighbouring cards always continue it, and a dug span drops its grass.
local function paintCap(index: number)
	local spec, cap, layer = capSpec, caps[index], layers[1]
	if not spec or not cap or not layer or index >= pointCount(layer) then
		return
	end
	local a, b = layerPoint(layer, index), layerPoint(layer, index + 1)
	local span = b - a
	local length = span.Magnitude
	if length < 1e-3 then
		cap.gui.Enabled = false
		return
	end
	local along = span / length
	local up = Vector2.new(-along.Y, along.X)
	local height = spec.Height
	local above = spec.SurfaceRow / spec.Pixels.Y * height
	local middle = (a + b) / 2 + up * (above - height / 2)
	cap.part.Size = Vector3.new(length + CAP_OVERLAP * 2, height, 0.05)
	cap.part.CFrame = CFrame.fromMatrix(
		ArenaContext.origin + Vector3.new(middle.X, middle.Y, CAP_Z),
		Vector3.new(along.X, along.Y, 0),
		Vector3.new(up.X, up.Y, 0)
	)
	local repeatLength = spec.Pixels.X / spec.Pixels.Y * height
	local startX = a.X - CAP_OVERLAP * along.X
	local pixels = (span.X + CAP_OVERLAP * 2 * along.X) / repeatLength * spec.Pixels.X
	local offset = math.min(startX % repeatLength / repeatLength * spec.Pixels.X, spec.Pixels.X - pixels)
	cap.label.ImageRectOffset = Vector2.new(offset, 0)
	cap.label.ImageRectSize = Vector2.new(pixels, spec.Pixels.Y)
	local piece = layer.pieces[index]
	cap.gui.Enabled = not (piece and layer.dug and piece.color == layer.dug)
end

local function buildCaps(ground: Folder, name: string)
	local spec = SceneryConfig.GrassCaps[name]
	local layer = layers[1]
	if not spec or not layer then
		return
	end
	capSpec = spec
	local folder = ArenaContext.MakeFolder("Cap", ground)
	local image = ImagesConfig.Backdrop(name)
	for index = 1, pointCount(layer) - 1 do
		local part = ArenaContext.MakePart(Vector3.one, WHITE, folder)
		part.Name = "Cap"
		part.Transparency = 1
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Back
		gui.LightInfluence = 0
		gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		gui.CanvasSize = Vector2.new(64, 64)
		local label = Instance.new("ImageLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Image = image
		label.Parent = gui
		gui.Parent = part
		caps[index] = { part = part, gui = gui, label = label }
		paintCap(index)
	end
end

-- Paper-thin flat sheets in front of the tanks, deepest band nearest the camera, so each band covers the one
-- above it below its own top line. Only the front faces are ever seen, so the ground reads as flat 2D art.
-- The grass reaches down to y = 0 because the coarse soil in front of it may sit a little lower than its line.
function GroundView.Build(container: Instance, seed: number)
	local theme = SceneryConfig.MapForSeed(seed)
	local bands = bandsFor(theme)
	local ground = ArenaContext.MakeFolder("Ground", container)
	for order, band in bands do
		local following = bands[order + 1]
		local layer: Layer = {
			offset = band.offset,
			depth = if following and not band.toFloor then following.offset - band.offset else nil,
			z = GROUND_FRONT_Z - (#bands - order) * LAYER_STEP,
			stride = band.stride,
			dug = band.dug,
			folder = ArenaContext.MakeFolder(band.name, ground),
			pieces = {},
		}
		for index = 1, pointCount(layer) - 1 do
			layer.pieces[index] = { color = band.color }
		end
		layers[order] = layer
		for index = 1, pointCount(layer) - 1 do
			paintSegment(layer, index)
		end
	end
	buildBedrock(ground, theme.rock)
	if theme.fringe then
		buildFringe(ground, theme.fringe)
	end
	if theme.cap then
		buildCaps(ground, theme.cap)
	end
end

-- A column's height also moves the curve's tangents at its neighbours, so one more column segment
-- each side is repainted.
function GroundView.Dig(first: number, last: number)
	local dugFirst, dugLast = (first - 1) * SMOOTHING + 1, (last + 1) * SMOOTHING
	local paintFirst, paintLast = math.max(1, (first - 2) * SMOOTHING + 1), (last + 2) * SMOOTHING
	for _, layer in layers do
		for fine = dugFirst, dugLast do
			markDug(layer, segmentOf(layer, fine))
		end
		local reach = layer.stride + 1
		for index = segmentOf(layer, paintFirst) - reach, segmentOf(layer, paintLast) + reach do
			paintSegment(layer, index)
		end
	end
	local top = layers[1]
	if top and capSpec then
		local reach = top.stride + 1
		for index = segmentOf(top, paintFirst) - reach, segmentOf(top, paintLast) + reach do
			paintCap(index)
		end
	end
	-- Dug ground has lost its grass, so its scallops go too.
	local width = ArenaConfig.ColumnWidth
	local lowX, highX = (first - 1) * width, last * width
	for _, scallop in scallops do
		if scallop.x >= lowX - GROUND.FringeSpacing and scallop.x <= highX + GROUND.FringeSpacing then
			placeScallop(scallop)
			if scallop.x >= lowX and scallop.x <= highX then
				scallop.part.Transparency = 1
			end
		end
	end
end

function GroundView.Reset()
	table.clear(layers)
	table.clear(scallops)
	table.clear(caps)
	capSpec = nil
end

return GroundView
