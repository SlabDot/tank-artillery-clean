--!strict
-- The lobby weapon range's strip of ground, in the colours of an arena vector ground: layered dirt under a grass lip
-- with scallops and tufts. Blasts redraw it, dug ground loses its grass for a scorched crust, and it refills between
-- shots.
local TweenService = game:GetService("TweenService")

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local WeaponRangeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponRangeConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")

local RANGE = WeaponRangeConfig
local STYLE = assert(SceneryConfig.VectorGrounds[RANGE.GroundStyle], "[RangeGround] unknown GroundStyle")
local GRASS = STYLE.Grass
local FLAT = 0.02
local MIN_THICKNESS = 0.05
local NORMAL_RUN = 0.5
local FRONT = ArenaConfig.Depth / 2
local DISC = 0.08
local RIM_Z = FRONT + 0.05
local SCALLOP_Z = FRONT + 0.1
local TUFT_SINK = 0.12
local BLADE_THICKNESS = 0.08
-- Turns a part's X axis toward the camera (+Z): cylinders become discs and wedges show their triangle.
local FACE_FRONT = CFrame.Angles(0, math.pi / 2, 0)
local FACE_FRONT_MIRRORED = CFrame.Angles(0, -math.pi / 2, 0)

type Piece = { part: BasePart, cframe: CFrame, size: Vector3, color: Color3?, shown: boolean }
type Scallop = { x: number, radius: number, disc: Part, rim: Part }
type Blade = { part: WedgePart, lean: number, height: number, width: number, mirrored: boolean }
type Tuft = { x: number, z: number, blades: { Blade } }
type Segment = {
	x0: number,
	x1: number,
	dug: boolean,
	moved: boolean,
	bands: { Part },
	wedge: WedgePart,
	crown: Part,
	body: Part,
	shade: Part,
	scallops: { Scallop },
	tufts: { Tuft },
}

export type Ground = {
	folder: Folder,
	origin: Vector3,
	heights: Terrain.Heights,
	baseline: Terrain.Heights,
	segments: { Segment },
}

local RangeGround = {}

local function newPart<T>(class: string, name: string, color: Color3, parent: Instance): T
	local part = Instance.new(class) :: any
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.Parent = parent
	return part
end

local function surface(ground: Ground, x: number): Vector2
	return Vector2.new(x, Terrain.HeightAt(ground.heights, x))
end

local function normalAt(ground: Ground, x: number): Vector2
	local direction = surface(ground, x + NORMAL_RUN) - surface(ground, x - NORMAL_RUN)
	local along = if direction.Magnitude > 1e-6 then direction.Unit else Vector2.xAxis
	return Vector2.new(-along.Y, along.X)
end

local function stratumTop(index: number, x: number): number
	local y = RANGE.StrataBases[index]
	for _, wave in STYLE.Strata[index].Waves do
		y += wave[2] * math.sin(x / wave[1] * math.pi * 2 + wave[3])
	end
	return y
end

local function at(ground: Ground, x: number, y: number, z: number): CFrame
	return CFrame.new(ground.origin + Vector3.new(x, y, z))
end

local function bandPieces(ground: Ground, segment: Segment, low: number, out: { Piece })
	local x0, x1 = segment.x0, segment.x1
	local middle, width = (x0 + x1) / 2, x1 - x0
	local bottom = 0
	for index, band in segment.bands do
		local stratum = #segment.bands - index
		local top = if stratum >= 1 then math.clamp(stratumTop(stratum, middle), bottom, low) else low
		local height = top - bottom
		table.insert(out, {
			part = band :: BasePart,
			cframe = at(ground, middle, bottom + height / 2, 0),
			size = Vector3.new(width, math.max(height, MIN_THICKNESS), ArenaConfig.Depth),
			shown = height > FLAT,
		})
		bottom = top
	end
end

-- One layer lying along the segment's surface, `from` to `to` studs under it.
local function layer(ground: Ground, segment: Segment, part: Part, from: number, to: number, color: Color3, shown: boolean): Piece
	local x0, x1 = segment.x0, segment.x1
	local h0, h1 = Terrain.HeightAt(ground.heights, x0), Terrain.HeightAt(ground.heights, x1)
	local width = x1 - x0
	local thickness = math.max(to - from, MIN_THICKNESS)
	return {
		part = part,
		cframe = at(ground, (x0 + x1) / 2, (h0 + h1) / 2, 0)
			* CFrame.Angles(0, 0, math.atan2(h1 - h0, width))
			* CFrame.new(0, GRASS.Lift - from - thickness / 2, 0),
		size = Vector3.new(math.sqrt(width * width + (h1 - h0) ^ 2) + RANGE.GrassOverlap, thickness, ArenaConfig.Depth + RANGE.GrassOverlap),
		color = color,
		shown = shown,
	}
end

local function decorPieces(ground: Ground, segment: Segment, out: { Piece })
	local grown = not segment.dug
	for _, scallop in segment.scallops do
		local hub = surface(ground, scallop.x) - normalAt(ground, scallop.x) * GRASS.Depth
		local rimSize = (scallop.radius + GRASS.RimWidth) * 2
		table.insert(out, {
			part = scallop.rim :: BasePart,
			cframe = at(ground, hub.X, hub.Y, RIM_Z) * FACE_FRONT,
			size = Vector3.new(DISC, rimSize, rimSize),
			shown = grown,
		})
		table.insert(out, {
			part = scallop.disc :: BasePart,
			cframe = at(ground, hub.X, hub.Y, SCALLOP_Z) * FACE_FRONT,
			size = Vector3.new(DISC, scallop.radius * 2, scallop.radius * 2),
			shown = grown,
		})
	end
	for _, tuft in segment.tufts do
		local p, n = surface(ground, tuft.x), normalAt(ground, tuft.x)
		local foot = p - n * TUFT_SINK
		local tilt = math.atan2(-n.X, n.Y)
		for _, blade in tuft.blades do
			table.insert(out, {
				part = blade.part :: BasePart,
				cframe = at(ground, foot.X, foot.Y, tuft.z)
					* CFrame.Angles(0, 0, tilt + blade.lean)
					* CFrame.new(0, blade.height / 2, 0)
					* (if blade.mirrored then FACE_FRONT_MIRRORED else FACE_FRONT),
				size = Vector3.new(BLADE_THICKNESS, blade.height, blade.width),
				shown = grown,
			})
		end
	end
end

local function layout(ground: Ground, segment: Segment): { Piece }
	local x0, x1 = segment.x0, segment.x1
	local h0, h1 = Terrain.HeightAt(ground.heights, x0), Terrain.HeightAt(ground.heights, x1)
	local low, high = math.min(h0, h1), math.max(h0, h1)
	local rise = high - low
	local pieces: { Piece } = {}
	bandPieces(ground, segment, low, pieces)
	table.insert(pieces, {
		part = segment.wedge :: BasePart,
		cframe = at(ground, (x0 + x1) / 2, low + rise / 2, 0) * CFrame.Angles(0, if h1 >= h0 then math.pi / 2 else -math.pi / 2, 0),
		size = Vector3.new(ArenaConfig.Depth, math.max(rise, MIN_THICKNESS), x1 - x0),
		shown = rise > FLAT,
	})
	local crust = STYLE.Crust
	if segment.dug then
		table.insert(pieces, layer(ground, segment, segment.crown, 0, crust.BurntDepth, crust.Burnt, true))
		table.insert(pieces, layer(ground, segment, segment.body, crust.BurntDepth, crust.Depth, crust.Scorched, true))
		table.insert(pieces, layer(ground, segment, segment.shade, GRASS.BodyDepth, GRASS.Depth, GRASS.Shade, false))
	else
		table.insert(pieces, layer(ground, segment, segment.crown, 0, GRASS.HighlightDepth, GRASS.Highlight, true))
		table.insert(pieces, layer(ground, segment, segment.body, GRASS.HighlightDepth, GRASS.BodyDepth, GRASS.Body, true))
		table.insert(pieces, layer(ground, segment, segment.shade, GRASS.BodyDepth, GRASS.Depth, GRASS.Shade, true))
	end
	decorPieces(ground, segment, pieces)
	return pieces
end

local function show(piece: Piece)
	piece.part.Transparency = if piece.shown then 0 else 1
	if piece.color then
		piece.part.Color = piece.color
	end
end

local function place(ground: Ground, segment: Segment)
	for _, piece in layout(ground, segment) do
		show(piece)
		piece.part.Size, piece.part.CFrame = piece.size, piece.cframe
	end
end

local function segmentAt(ground: Ground, x: number): Segment?
	local index = math.floor((x - RANGE.DrawFrom) / RANGE.SegmentStuds) + 1
	return ground.segments[math.clamp(index, 1, #ground.segments)]
end

-- Decoration is laid out from a fixed seed, so the strip looks the same every time it is built.
local function decorate(ground: Ground, folder: Folder)
	local rng = Random.new(RANGE.DecorSeed)
	local x = RANGE.DrawFrom
	while x < RANGE.DrawTo do
		local radius = rng:NextNumber(GRASS.ScallopRadius.Min, GRASS.ScallopRadius.Max)
		local segment = segmentAt(ground, x)
		if segment then
			table.insert(segment.scallops, {
				x = x,
				radius = radius,
				rim = newPart("Part", "ScallopRim", GRASS.Rim, folder),
				disc = newPart("Part", "Scallop", GRASS.Scallop, folder),
			})
		end
		x += radius * rng:NextNumber(GRASS.ScallopSpacing.Min, GRASS.ScallopSpacing.Max)
	end
	for _, row in RANGE.TuftRows do
		local spec = STYLE.Tufts
		x = RANGE.DrawFrom + rng:NextNumber(0, row.Spacing)
		while x < RANGE.DrawTo do
			local segment = segmentAt(ground, x)
			if segment then
				local tuft: Tuft = { x = x, z = row.Z, blades = {} }
				local count = rng:NextInteger(math.floor(spec.Blades.Min), math.floor(spec.Blades.Max))
				local height = rng:NextNumber(spec.Height.Min, spec.Height.Max) * row.Scale
				for blade = 1, count do
					local color = if blade % 2 == 0 then spec.Dark else spec.Light
					table.insert(tuft.blades, {
						part = newPart("WedgePart", "Blade", color, folder),
						lean = (blade - (count + 1) / 2) / count * 1.3,
						height = height * rng:NextNumber(0.75, 1.05),
						width = height * 0.32,
						mirrored = blade > (count + 1) / 2,
					})
				end
				table.insert(segment.tufts, tuft)
			end
			x += row.Spacing * rng:NextNumber(0.6, 1.2)
		end
	end
end

function RangeGround.Build(parent: Instance, origin: Vector3, heights: Terrain.Heights): Ground
	local folder = Instance.new("Folder")
	folder.Name = "Ground"
	local ground: Ground = {
		folder = folder,
		origin = origin,
		heights = table.clone(heights),
		baseline = table.clone(heights),
		segments = {},
	}
	local colors = { STYLE.Dirt }
	for index = 1, #RANGE.StrataBases do
		table.insert(colors, 1, STYLE.Strata[index].Color)
	end
	local step = RANGE.SegmentStuds
	local x = RANGE.DrawFrom
	while x < RANGE.DrawTo - 1e-6 do
		local bands = {}
		for index, color in colors do
			bands[index] = newPart("Part", "Dirt", color, folder)
		end
		table.insert(ground.segments, {
			x0 = x,
			x1 = math.min(x + step, RANGE.DrawTo),
			dug = false,
			moved = false,
			bands = bands,
			wedge = newPart("WedgePart", "Slope", STYLE.Dirt, folder),
			crown = newPart("Part", "GrassTop", GRASS.Highlight, folder),
			body = newPart("Part", "Grass", GRASS.Body, folder),
			shade = newPart("Part", "GrassShade", GRASS.Shade, folder),
			scallops = {},
			tufts = {},
		})
		x += step
	end
	decorate(ground, folder)
	for _, segment in ground.segments do
		place(ground, segment)
	end
	folder.Parent = parent
	return ground
end

local function droppedAt(ground: Ground, x: number): number
	return Terrain.HeightAt(ground.baseline, x) - Terrain.HeightAt(ground.heights, x)
end

-- Call after `ground.heights` took a blast's slice for columns `first`..`last`. Ground that sank at least
-- DigDepth loses its grass; ground that rose (a dirt weapon) keeps it.
function RangeGround.Dig(ground: Ground, first: number, last: number)
	local width = ArenaConfig.ColumnWidth
	local low, high = (first - 1) * width - RANGE.SegmentStuds, last * width + RANGE.SegmentStuds
	for _, segment in ground.segments do
		if segment.x1 >= low and segment.x0 <= high then
			local middle = (segment.x0 + segment.x1) / 2
			local sunk = math.max(droppedAt(ground, segment.x0), droppedAt(ground, middle), droppedAt(ground, segment.x1))
			segment.dug = segment.dug or sunk >= RANGE.DigDepth
			segment.moved = true
			place(ground, segment)
		end
	end
end

function RangeGround.Apply(ground: Ground, first: number, last: number, slice: { any })
	for offset, height in slice do
		local column = first + offset - 1
		if type(height) == "number" and column >= 1 and column <= #ground.heights then
			ground.heights[column] = height
		end
	end
	RangeGround.Dig(ground, first, last)
end

-- Pours the dug ground back to `heights` over `seconds`.
function RangeGround.Refill(ground: Ground, heights: Terrain.Heights, seconds: number)
	for _, segment in ground.segments do
		for _, x in { segment.x0, segment.x1 } do
			if math.abs(Terrain.HeightAt(ground.heights, x) - Terrain.HeightAt(heights, x)) > FLAT then
				segment.moved = true
			end
		end
	end
	table.clear(ground.heights)
	table.move(heights, 1, #heights, 1, ground.heights)
	ground.baseline = table.clone(heights)
	local info = TweenInfo.new(seconds, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	for _, segment in ground.segments do
		if not segment.moved and not segment.dug then
			continue
		end
		segment.dug = false
		segment.moved = false
		for _, piece in layout(ground, segment) do
			show(piece)
			TweenService:Create(piece.part, info, { Size = piece.size, CFrame = piece.cframe }):Play()
		end
	end
end

-- Hides or brings back the grass tufts between `fromX` and `toX`, so a prop laid on the strip is not poked through.
function RangeGround.HideTufts(ground: Ground, fromX: number, toX: number, hidden: boolean)
	for _, segment in ground.segments do
		for _, tuft in segment.tufts do
			if tuft.x >= fromX and tuft.x <= toX then
				for _, blade in tuft.blades do
					blade.part.Transparency = if hidden or segment.dug then 1 else 0
				end
			end
		end
	end
end

function RangeGround.HeightAt(ground: Ground, x: number): number
	return Terrain.HeightAt(ground.heights, x)
end

return RangeGround
