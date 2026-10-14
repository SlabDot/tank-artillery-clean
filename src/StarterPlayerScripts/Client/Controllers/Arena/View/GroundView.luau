--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../Fx/ArenaScale")
local ArenaContext = require("./ArenaContext")
local GroundMesh = require("./GroundMesh")
local GroundRock = require("./GroundRock")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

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
-- In front of the part ground, its fringe and the mesh ground's layers; behind the grass caps.
local VOID_Z = GROUND_FRONT_Z + 0.08
local CAP_Z = GROUND_FRONT_Z + 0.1
local CAP_OVERLAP = 0.12
local BEAM_SEGMENTS = 2
-- Ground this far under the skyline has rock over it: a cave floor.
local CAVE_FLOOR_GAP = 1
local FACE_CAMERA = CFrame.Angles(0, math.pi / 2, 0)

type Piece = { body: Part?, slope: WedgePart?, color: Color3 }
type Layer = {
	offset: number,
	depth: number?,
	z: number,
	stride: number,
	dug: Color3?,
	textured: boolean,
	folder: Folder,
	pieces: { Piece },
}
type Band = {
	name: string,
	offset: number,
	color: Color3,
	dug: Color3?,
	stride: number,
	toFloor: boolean,
	textured: boolean,
}
type Scallop = { part: Part, x: number }
type Card = { part: Part, gui: SurfaceGui, label: ImageLabel }
type Cap = { beam: Beam, tip: Card? }

local GroundView = {}

local log = Log.new("GroundView")

local layers: { Layer } = {}
local scallops: { Scallop } = {}
local caps: { Cap } = {}
local capSpec: SceneryConfig.GrassCap? = nil
local capPoints: { Attachment } = {}
local dirtSpec: SceneryConfig.DirtArt? = nil
local voidFolder: Folder? = nil
local voidParts: { [number]: Part } = {}

local function lastColumnPoint(): number
	return #ArenaContext.baseHeights + 2
end

local function lastPoint(): number
	return (lastColumnPoint() - 1) * SMOOTHING + 1
end

-- The polyline Terrain.HeightAt samples: flat ends at the map edges, then one point per column centre.
-- Segment k joins point k and k + 1, so column c touches segments c and c + 1.
local function columnPoint(index: number): Vector2
	local heights = ArenaContext.baseHeights
	local count = #ArenaContext.baseHeights
	if index <= 1 then
		return Vector2.new(0, heights[1])
	elseif index >= count + 2 then
		return Vector2.new(Terrain.Width(ArenaContext.baseHeights), heights[count])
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

-- Lays the dirt image on a face, offset so the texture is pinned to the world: every piece shows its own patch
-- of one continuous painting, and the wedges' triangle faces clip it to the slope.
local function paintDirt(part: BasePart, face: Enum.NormalId, left: number, top: number)
	local spec = dirtSpec
	if not spec then
		return
	end
	local texture = part:FindFirstChild("Dirt") :: Texture?
	if not texture then
		local created = Instance.new("Texture")
		created.Name = "Dirt"
		created.Texture = ImagesConfig.Backdrop(spec.Image)
		created.StudsPerTileU = ArenaScale.Studs(spec.TileStuds.X)
		created.StudsPerTileV = ArenaScale.Studs(spec.TileStuds.Y)
		created.Parent = part
		texture = created
	end
	local dirt = texture :: Texture
	dirt.Face = face
	dirt.OffsetStudsU = ArenaScale.Studs(left % spec.TileStuds.X)
	dirt.OffsetStudsV = ArenaScale.Studs((spec.Top - top) % spec.TileStuds.Y)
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
		body.Size = ArenaScale.Vector(Vector3.new(width, low - bottom, GROUND_SHEET))
		body.Position = ArenaScale.Out(origin + Vector3.new(a.X - left + width / 2, (low + bottom) / 2, layer.z))
		if layer.textured then
			paintDirt(body, Enum.NormalId.Back, a.X - left, low)
		end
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
		slope.Size = ArenaScale.Vector(Vector3.new(GROUND_SHEET, rise, run))
		local middle = origin + Vector3.new((a.X + b.X) / 2, base + rise / 2, layer.z)
		slope.CFrame = ArenaScale.OutFrame(CFrame.fromMatrix(middle, depthAxis, Vector3.yAxis))
		if layer.textured then
			-- Local +X is the depth axis, so the triangle face toward the camera is Left or Right with it.
			local face = if b.Y > a.Y then Enum.NormalId.Left else Enum.NormalId.Right
			paintDirt(slope, face, a.X, high)
		end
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

-- A column dug down to the bottom of the map shows the void instead of the strata under it (paintVoid).
local function paintVoid(column: number)
	local height = ArenaContext.baseHeights[column]
	local open = height ~= nil and height <= ArenaConfig.MinHeight + TankConfig.Fall.OutStuds
	local part = voidParts[column]
	if not open then
		if part then
			part.Transparency = 1
		end
		return
	end
	local folder = voidFolder
	if not part and folder then
		local made = ArenaContext.MakePart(
			Vector3.new(ArenaConfig.ColumnWidth + SEAM_OVERLAP * 2, ROCK_DEPTH, GROUND_SHEET),
			GROUND.VoidColor,
			folder
		)
		made.Name = "Void"
		voidParts[column] = made
		part = made
	end
	if part then
		part.Transparency = 0
		local x = Terrain.ColumnCenter(column)
		part.Position = ArenaScale.Out(ArenaContext.origin + Vector3.new(x, height - ROCK_DEPTH / 2, VOID_Z))
	end
end

-- Flat, full-width strata under the playfield, covered column by column by the void where the ground is dug
-- through.
local function buildBedrock(ground: Folder, rock: { SceneryConfig.Stratum }, start: number)
	local folder = ArenaContext.MakeFolder("Bedrock", ground)
	local origin = ArenaContext.origin
	local width = Terrain.Width(ArenaContext.baseHeights)
	local top = start
	local spec = dirtSpec
	if spec then
		local depth = spec.TileStuds.Y - spec.Top
		local slab = ArenaContext.MakePart(Vector3.new(width, depth, GROUND_SHEET), rock[1].color, folder)
		slab.Name = "PaintedDirt"
		slab.Position = ArenaScale.Out(origin + Vector3.new(width / 2, -depth / 2, GROUND_FRONT_Z))
		paintDirt(slab, Enum.NormalId.Back, 0, 0)
		top = -depth
	end
	for index, stratum in rock do
		local height = if index < #rock then stratum.thickness else ROCK_DEPTH + top
		local slab = ArenaContext.MakePart(Vector3.new(width, height, GROUND_SHEET), stratum.color, folder)
		slab.Name = `Stratum_{index}`
		slab.Position = ArenaScale.Out(origin + Vector3.new(width / 2, top - height / 2, GROUND_FRONT_Z))
		top -= height
	end
end

local function bandsFor(theme: SceneryConfig.Theme): { Band }
	local soil = theme.soil
	local topSoil = theme.dug or soil[1].color
	local textured = theme.dirt ~= nil
	-- Under painted grass the flat bands are dirt, so nothing green peeks out where the strip rounds off a rim.
	local hidden = if theme.cap then topSoil else nil
	local bands: { Band } = {
		{
			name = "GrassEdge",
			offset = 0,
			color = hidden or theme.grassEdge,
			dug = theme.dugEdge or topSoil:Lerp(WHITE, GROUND.DugEdgeLighten),
			stride = GROUND.SurfaceStride,
			toFloor = false,
			textured = false,
		},
		{
			name = "Grass",
			offset = GROUND.EdgeBand,
			color = hidden or theme.grass,
			dug = theme.dug or topSoil:Lerp(WHITE, GROUND.DugGrassLighten),
			stride = GROUND.SurfaceStride,
			toFloor = true,
			textured = textured,
		},
	}
	local offset = GROUND.EdgeBand + GROUND.GrassBand
	for index, stratum in soil do
		table.insert(bands, {
			name = `Soil_{index}`,
			offset = offset,
			color = if hidden and index < #soil then hidden else stratum.color,
			dug = if theme.dug and index < #soil then theme.dug else nil,
			stride = GROUND.SoilStride,
			toFloor = index == #soil,
			textured = textured,
		})
		offset += stratum.thickness
	end
	return bands
end

local function placeScallop(scallop: Scallop)
	local y = Terrain.HeightAt(ArenaContext.baseHeights, scallop.x) - GROUND.EdgeBand - GROUND.GrassBand
	local at = ArenaContext.origin + Vector3.new(scallop.x, y, FRINGE_Z)
	scallop.part.CFrame = ArenaScale.OutFrame(CFrame.new(at) * FACE_CAMERA)
end

-- Round discs along the bottom of the grass, half hanging into the soil, give the art's scalloped grass edge.
local function buildFringe(ground: Folder, color: Color3)
	local folder = ArenaContext.MakeFolder("Fringe", ground)
	local size = Vector3.new(GROUND_SHEET, GROUND.FringeSize, GROUND.FringeSize)
	for x = GROUND.FringeSpacing / 2, Terrain.Width(ArenaContext.baseHeights), GROUND.FringeSpacing do
		local part = ArenaContext.MakePart(size, color, folder)
		part.Name = "Scallop"
		part.Shape = Enum.PartType.Cylinder
		local scallop = { part = part, x = x }
		placeScallop(scallop)
		table.insert(scallops, scallop)
	end
end

local function makeCard(name: string, image: string, parent: Instance): Card
	local part = ArenaContext.MakePart(Vector3.one, WHITE, parent)
	part.Name = name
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
	return { part = part, gui = gui, label = label }
end

local function placeCard(card: Card, middle: Vector2, along: Vector2, size: Vector2, z: number)
	card.part.Size = ArenaScale.Vector(Vector3.new(size.X, size.Y, 0.05))
	card.part.CFrame = ArenaScale.OutFrame(CFrame.fromMatrix(
		ArenaContext.origin + Vector3.new(middle.X, middle.Y, z),
		Vector3.new(along.X, along.Y, 0),
		Vector3.new(-along.Y, along.X, 0)
	))
end

local function grassGone(index: number): boolean
	local layer = layers[1]
	local piece = layer and layer.pieces[index]
	return piece ~= nil and layer.dug ~= nil and piece.color == layer.dug
end

-- The last grass span before dug ground gets a rounded end piece laid back over its neighbours, so the grass
-- rolls off the rim; the span's own square card is hidden under it.
local function paintTip(
	cap: Cap,
	spec: SceneryConfig.GrassCap,
	side: string?,
	a: Vector2,
	b: Vector2,
	along: Vector2
)
	local ends = spec.Ends
	if not side or not ends then
		if cap.tip then
			cap.tip.gui.Enabled = false
		end
		return
	end
	local image = ImagesConfig.Backdrop(if side == "Right" then ends.Right else ends.Left)
	local tip = cap.tip or makeCard("CapEnd", image, (cap.beam.Parent :: Instance).Parent :: Instance)
	cap.tip = tip
	tip.label.Image = image
	local height = spec.Height
	local length = height * ends.Pixels.X / ends.Pixels.Y
	local above = spec.SurfaceRow / spec.Pixels.Y * height
	local up = Vector2.new(-along.Y, along.X)
	local anchor = if side == "Right" then b + along * CAP_OVERLAP else a - along * CAP_OVERLAP
	local inward = if side == "Right" then -along else along
	local middle = anchor + inward * (length / 2) + up * (above - height / 2)
	placeCard(tip, middle, along, Vector2.new(length, height), CAP_Z + 0.02)
	tip.gui.Enabled = true
end

local function capPoint(layer: Layer, index: number): Vector2
	return layerPoint(layer, math.clamp(index, 1, pointCount(layer)))
end

-- Each surface point carries an attachment set below the surface by the strip's offset, aimed along the ground.
-- Neighbouring beams share these, so the ribbon bends smoothly from one span into the next.
local function placeCapPoint(index: number)
	local spec, layer, attachment = capSpec, layers[1], capPoints[index]
	if not spec or not layer or not attachment then
		return
	end
	local here = capPoint(layer, index)
	local direction = capPoint(layer, index + 1) - capPoint(layer, index - 1)
	local along = if direction.Magnitude > 1e-6 then direction.Unit else Vector2.xAxis
	local up = Vector2.new(-along.Y, along.X)
	local height = spec.Height
	local centre = here + up * (spec.SurfaceRow / spec.Pixels.Y * height - height / 2)
	attachment.WorldPosition = ArenaScale.Out(ArenaContext.origin + Vector3.new(centre.X, centre.Y, CAP_Z))
	attachment.WorldAxis = Vector3.new(along.X, along.Y, 0)
	attachment.WorldSecondaryAxis = Vector3.new(up.X, up.Y, 0)
end

-- One beam of the painted grass per drawn span. Its texture repeat is stretched by the span's slope and offset by
-- x, so the strip lines up with its neighbours however the ground tilts or gets dug.
local function paintCap(index: number)
	local spec, cap, layer = capSpec, caps[index], layers[1]
	if not spec or not cap or not layer or index >= pointCount(layer) then
		return
	end
	local a, b = layerPoint(layer, index), layerPoint(layer, index + 1)
	local span = b - a
	local length = span.Magnitude
	if length < 1e-3 or span.X < 1e-3 or grassGone(index) then
		cap.beam.Enabled = false
		paintTip(cap, spec, nil, a, b, Vector2.xAxis)
		return
	end
	local repeatLength = spec.Pixels.X / spec.Pixels.Y * spec.Height
	local beam = cap.beam
	beam.CurveSize0 = ArenaScale.Studs(length / 3)
	beam.CurveSize1 = ArenaScale.Studs(length / 3)
	beam.TextureLength = ArenaScale.Studs(repeatLength * length / span.X)
	beam:SetTextureOffset(a.X / repeatLength % 1)
	local last = pointCount(layer) - 1
	local side = if index < last and grassGone(index + 1)
		then "Right"
		elseif index > 1 and grassGone(index - 1) then "Left"
		else nil
	beam.Enabled = side == nil
	paintTip(cap, spec, side, a, b, span / length)
end

local function buildCaps(ground: Folder, name: string)
	local spec = SceneryConfig.GrassCaps[name]
	local layer = layers[1]
	if not spec or not layer then
		return
	end
	capSpec = spec
	local folder = ArenaContext.MakeFolder("Cap", ground)
	local holder = ArenaContext.MakePart(Vector3.one, WHITE, folder)
	holder.Name = "CapPoints"
	holder.Transparency = 1
	holder.Position = ArenaContext.origin
	for index = 1, pointCount(layer) do
		local attachment = Instance.new("Attachment")
		attachment.Parent = holder
		capPoints[index] = attachment
		placeCapPoint(index)
	end
	local image = ImagesConfig.Backdrop(spec.Beam)
	for index = 1, pointCount(layer) - 1 do
		local beam = Instance.new("Beam")
		beam.Attachment0 = capPoints[index]
		beam.Attachment1 = capPoints[index + 1]
		beam.Texture = image
		beam.TextureMode = Enum.TextureMode.Wrap
		beam.TextureSpeed = 0
		beam.Width0 = ArenaScale.Studs(spec.Height)
		beam.Width1 = ArenaScale.Studs(spec.Height)
		beam.FaceCamera = true
		beam.LightInfluence = 0
		beam.Segments = BEAM_SEGMENTS
		beam.Transparency = NumberSequence.new(0)
		beam.Parent = holder
		caps[index] = { beam = beam }
		paintCap(index)
	end
end

-- Paper-thin flat sheets in front of the tanks, deepest band nearest the camera, so each band covers the one
-- above it below its own top line. Only the front faces are ever seen, so the ground reads as flat 2D art.
-- The grass reaches down to y = 0 because the coarse soil in front of it may sit a little lower than its line.
-- Part ground is drawn by the time Build returns; mesh ground streams in a moment later.
function GroundView.IsDrawn(): boolean
	return not GroundMesh.Active() or GroundMesh.Drawn()
end

-- A column's height also moves the curve's tangents at its neighbours, so one more column segment
-- each side is repainted.
local function digBase(first: number, last: number)
	for column = math.max(1, first - 1), math.min(#ArenaContext.baseHeights, last + 1) do
		paintVoid(column)
	end
	if GroundMesh.Active() then
		GroundMesh.Dig(first, last)
		return
	end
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
		local lo, hi = segmentOf(top, paintFirst) - reach, segmentOf(top, paintLast) + reach
		for index = lo, hi + 1 do
			placeCapPoint(index)
		end
		for index = lo, hi do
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

-- A cave's floor is under rock, so it is drawn as bare dug ground, not grass.
local function markCaveFloors()
	local heights, base = ArenaContext.heights, ArenaContext.baseHeights
	local runStart: number? = nil
	for column = 1, #heights + 1 do
		local cave = column <= #heights and heights[column] - base[column] > CAVE_FLOOR_GAP
		if cave and not runStart then
			runStart = column
		elseif not cave and runStart then
			digBase(runStart, column - 1)
			runStart = nil
		end
	end
end

function GroundView.Dig(first: number, last: number)
	Terrain.BaseTops(ArenaContext.heights, ArenaContext.baseHeights, first, last)
	GroundRock.Dig(first, last)
	digBase(first, last)
end

function GroundView.Build(container: Instance, seed: number)
	local theme = SceneryConfig.MapForSeed(seed)
	local ground = ArenaContext.MakeFolder("Ground", container)
	ArenaContext.baseHeights = table.create(#ArenaContext.heights, 0)
	Terrain.BaseTops(ArenaContext.heights, ArenaContext.baseHeights, 1, #ArenaContext.heights)
	GroundRock.Build(ground, theme)
	voidFolder = ArenaContext.MakeFolder("Void", ground)
	log:Info(
		"building %s ground (vector %s, mesh wanted %s)",
		theme.name,
		tostring(theme.vector),
		tostring(GroundMesh.Wanted(theme))
	)
	if GroundMesh.Wanted(theme) then
		local built, reason = GroundMesh.Build(ground, theme)
		if built then
			buildBedrock(ground, theme.rock, GroundMesh.Bottom(theme))
			GroundMesh.Dig(1, #ArenaContext.heights)
			return
		end
		log:Warn("mesh ground unavailable, drawing parts instead: %s", tostring(reason))
	end
	dirtSpec = if theme.dirt then SceneryConfig.DirtArts[theme.dirt] else nil
	local bands = bandsFor(theme)
	for order, band in bands do
		local following = bands[order + 1]
		local layer: Layer = {
			offset = band.offset,
			depth = if following and not band.toFloor then following.offset - band.offset else nil,
			z = GROUND_FRONT_Z - (#bands - order) * LAYER_STEP,
			stride = band.stride,
			dug = band.dug,
			textured = band.textured and dirtSpec ~= nil,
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
	buildBedrock(ground, theme.rock, 0)
	log:Info("part ground built: %d bands, painted grass %s", #layers, tostring(theme.cap ~= nil))
	if theme.fringe then
		buildFringe(ground, theme.fringe)
	end
	if theme.cap then
		buildCaps(ground, theme.cap)
	end
	markCaveFloors()
end

function GroundView.Reset()
	GroundMesh.Reset()
	GroundRock.Reset()
	table.clear(layers)
	table.clear(scallops)
	table.clear(caps)
	table.clear(capPoints)
	capSpec = nil
	dirtSpec = nil
	voidFolder = nil
	table.clear(voidParts)
end

return GroundView
