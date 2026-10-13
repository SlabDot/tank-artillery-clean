--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local TerrainProfiles = require("@game/ReplicatedStorage/Shared/Util/Match/TerrainShapes/TerrainProfiles")
local TerrainLand = require("@game/ReplicatedStorage/Shared/Util/Match/TerrainShapes/TerrainLand")
local TerrainSculpt = require("@game/ReplicatedStorage/Shared/Util/Match/TerrainShapes/TerrainSculpt")

-- The top of the ground in each column. A generated map also carries its full rock (caves, overhangs, islands) as
-- Land, attached to its Heights table; `heights[column]` is always that land's top, so code that only needs the
-- skyline keeps reading heights, and collisions ask IsSolid / GroundBelow.
export type Heights = { number }
export type Land = TerrainLand.Land
export type Spans = TerrainLand.Spans

local Terrain = {}

type Layout = { pads: { TerrainSculpt.Span }, gaps: { TerrainSculpt.Span } }

local SIZE = ArenaConfig.Size
local FEATURES = ArenaConfig.Features
local FEATURE_KINDS = { "Knoll", "Dip", "Ridge", "Shelf" }

local layouts: { [number]: Layout } = {}
local lands: { [Heights]: Land } = setmetatable({}, { __mode = "k" }) :: any

local function clampHeight(height: number): number
	return math.clamp(height, ArenaConfig.MinHeight, ArenaConfig.MaxHeight)
end

-- Bigger matches play on a wider map, so a 5v5 has room to spread out and drive.
function Terrain.ColumnsFor(tankCount: number): number
	local extra = math.max(0, tankCount - SIZE.BaseTanks) * SIZE.ColumnsPerExtraTank
	return math.min(ArenaConfig.Columns + extra, SIZE.MaxColumns)
end

function Terrain.Width(heights: Heights): number
	return #heights * ArenaConfig.ColumnWidth
end

-- Extra fuel on a wide map, scaled by how much wider than the base map it is.
function Terrain.FuelMul(heights: Heights): number
	local extra = math.max(0, #heights / ArenaConfig.Columns - 1)
	return 1 + extra * SIZE.FuelPerExtraWidth
end

function Terrain.ColumnOf(heights: Heights, x: number): number
	return math.clamp(math.floor(x / ArenaConfig.ColumnWidth) + 1, 1, #heights)
end

function Terrain.ColumnCenter(column: number): number
	return (column - 0.5) * ArenaConfig.ColumnWidth
end

-- Where ArenaService seats `count` tanks, left to right, before any shuffle.
function Terrain.SpawnSlots(count: number): { number }
	local width = Terrain.ColumnsFor(count) * ArenaConfig.ColumnWidth
	local usable = width * (1 - ArenaConfig.SpawnInset * 2)
	local spawnSpan = ArenaConfig.SpawnSpan
	local span = math.min(usable, spawnSpan.Duel + spawnSpan.PerExtraTank * math.max(0, count - 2))
	local inset = (width - span) / 2
	local slots = table.create(count, 0)
	for index = 1, count do
		slots[index] = inset + span * (index - 0.5) / count
	end
	return slots
end

-- Pads are flattened only where this match's tanks will sit, so small matches keep their hills.
local function buildPadsAndGaps(tankCount: number): Layout
	local spans: { TerrainSculpt.Span } = {}
	for _, x in Terrain.SpawnSlots(tankCount) do
		table.insert(spans, { lo = x - ArenaConfig.SpawnPadHalfWidth, hi = x + ArenaConfig.SpawnPadHalfWidth })
	end
	table.sort(spans, function(a, b)
		return a.lo < b.lo
	end)

	local merged: { TerrainSculpt.Span } = {}
	for _, span in spans do
		local previous = merged[#merged]
		if previous and span.lo - previous.hi < ArenaConfig.SpawnPadBlend * 2 then
			previous.hi = math.max(previous.hi, span.hi)
		else
			table.insert(merged, { lo = span.lo, hi = span.hi })
		end
	end

	local found: { TerrainSculpt.Span } = {}
	local cursor = 0
	for _, pad in merged do
		table.insert(found, { lo = cursor, hi = pad.lo })
		cursor = pad.hi
	end
	table.insert(found, { lo = cursor, hi = Terrain.ColumnsFor(tankCount) * ArenaConfig.ColumnWidth })
	return { pads = merged, gaps = found }
end

local function styleOf(styleId: string?): ArenaConfig.MapStyle
	for _, style in ArenaConfig.MapStyles do
		if style.id == styleId then
			return style
		end
	end
	return ArenaConfig.MapStyles[1]
end

local function pickLandform(rng: Random, style: ArenaConfig.MapStyle?, avoid: string?): string
	local allowed = style and style.landforms
	local pool = {}
	local total = 0
	for _, landform in ArenaConfig.Landforms do
		local wanted = not allowed or table.find(allowed, landform.id) ~= nil
		if wanted and (landform.id ~= avoid or (allowed and #allowed == 1)) then
			table.insert(pool, landform)
			total += landform.weight
		end
	end
	local roll = rng:NextNumber(0, total)
	for _, landform in pool do
		roll -= landform.weight
		if roll <= 0 then
			return landform.id
		end
	end
	return pool[#pool].id
end

function Terrain.Landform(seed: number): string
	return pickLandform(Random.new(seed), nil)
end

local function gapsWithin(gaps: { TerrainSculpt.Span }, lo: number, hi: number): { TerrainSculpt.Span }
	local found: { TerrainSculpt.Span } = {}
	for _, gap in gaps do
		local from, to = math.max(gap.lo, lo), math.min(gap.hi, hi)
		if to > from then
			table.insert(found, { lo = from - lo, hi = to - lo })
		end
	end
	if #found == 0 then
		table.insert(found, { lo = 0, hi = hi - lo })
	end
	return found
end

local function segmentCount(columns: number): number
	if columns <= ArenaConfig.Columns then
		return 1
	end
	return math.max(2, math.round(columns * ArenaConfig.ColumnWidth / SIZE.SegmentStuds))
end

-- A wide map is stitched from several landforms side by side, each cross-faded into the next, so a big match gets
-- a valley here, a mountain range there, instead of one shape stretched thin.
local function stitched(rng: Random, style: ArenaConfig.MapStyle, columns: number, gaps: { TerrainSculpt.Span }): Heights
	local count = segmentCount(columns)
	local columnWidth = ArenaConfig.ColumnWidth
	local width = columns * columnWidth
	local blend = if count > 1 then SIZE.Blend else 0
	local sums = table.create(columns, 0)
	local weights = table.create(columns, 0)
	local previous: string? = nil
	for index = 1, count do
		local lo = math.max(0, width * (index - 1) / count - blend)
		local hi = math.min(width, width * index / count + blend)
		local first = math.floor(lo / columnWidth) + 1
		local last = math.min(columns, math.floor(hi / columnWidth))
		local landform = pickLandform(rng, style, previous)
		previous = landform
		local part = TerrainProfiles[landform]({
			rng = rng,
			width = (last - first + 1) * columnWidth,
			columns = last - first + 1,
			gaps = gapsWithin(gaps, lo, hi),
		})
		for column = first, last do
			local x = Terrain.ColumnCenter(column)
			local weight = 1
			if blend > 0 then
				local edge = math.min(if index > 1 then x - lo else math.huge, if index < count then hi - x else math.huge)
				local t = math.clamp(edge / (blend * 2), 0, 1)
				weight = math.max(1e-3, t * t * (3 - 2 * t))
			end
			sums[column] += part[column - first + 1] * weight
			weights[column] += weight
		end
	end
	for column = 1, columns do
		sums[column] /= math.max(weights[column], 1e-3)
	end
	return sums
end

local function between(rng: Random, range: { number }): number
	return rng:NextNumber(range[1], range[2])
end

-- Small set pieces between the spawns: a knoll to hide behind, a dip to roll into, a sharp ridge, a little shelf.
local function addFeatures(rng: Random, heights: Heights, gaps: { TerrainSculpt.Span })
	local open: { TerrainSculpt.Span } = {}
	for _, gap in gaps do
		if gap.hi - gap.lo > ArenaConfig.SpawnPadBlend * 4 then
			table.insert(open, gap)
		end
	end
	if #open == 0 then
		return
	end
	local count = math.max(1, math.round(Terrain.Width(heights) / FEATURES.PerStuds))
	for _ = 1, count do
		local gap = open[rng:NextInteger(1, #open)]
		local margin = ArenaConfig.SpawnPadBlend * 2
		local x = rng:NextNumber(gap.lo + margin, gap.hi - margin)
		local kind = FEATURE_KINDS[rng:NextInteger(1, #FEATURE_KINDS)]
		local spec = FEATURES[kind]
		local half, height = between(rng, spec.halfWidth), between(rng, spec.height)
		if kind == "Shelf" then
			local shoulder = height * 1.5 / ArenaConfig.HillMaxSlope
			TerrainSculpt.Plateau(heights, x - half, x + half, height, shoulder)
		else
			local sign = if kind == "Dip" then -1 else 1
			local slope = if kind == "Ridge" then ArenaConfig.HillMaxSlope * 1.4 else ArenaConfig.HillMaxSlope
			TerrainSculpt.Hill(heights, x, half, sign * height, slope)
		end
	end
end

local function landParams(style: ArenaConfig.MapStyle): TerrainLand.Params
	local params = table.clone(ArenaConfig.Land) :: any
	local overrides = style.land
	if overrides then
		for key, value in overrides do
			params[key] = value
		end
	end
	return params
end

function Terrain.LandOf(heights: Heights): Land?
	return lands[heights]
end

-- Gives `heights` its rock and rewrites every column's height to that rock's top.
function Terrain.Attach(heights: Heights, land: Land)
	lands[heights] = land
	for column, spans in land do
		heights[column] = TerrainLand.Top(spans)
	end
end

-- Writes the floor-standing ground's top of columns `first`..`last` into `into`: the heights themselves without land.
function Terrain.BaseTops(heights: Heights, into: Heights, first: number, last: number)
	local land = lands[heights]
	for column = math.max(1, first), math.min(#heights, last) do
		into[column] = if land then TerrainLand.BaseTop(land[column]) else heights[column]
	end
end

-- A copy with its own rock, for planning a shot without touching the match's ground.
function Terrain.Clone(heights: Heights): Heights
	local copy = table.clone(heights)
	local land = lands[heights]
	if land then
		lands[copy] = TerrainLand.Clone(land)
	end
	return copy
end

function Terrain.IsSolid(heights: Heights, x: number, y: number): boolean
	local land = lands[heights]
	if not land then
		return y <= Terrain.HeightAt(heights, x)
	end
	if y > heights[Terrain.ColumnOf(heights, x)] then
		return false
	end
	return TerrainLand.Solid(land[Terrain.ColumnOf(heights, x)], y)
end

-- Where something at height `y` comes to rest: the top of the rock at or below it, linear between column centres
-- like HeightAt. Without land it is the ground's top.
function Terrain.GroundBelow(heights: Heights, x: number, y: number): number
	local land = lands[heights]
	if not land then
		return Terrain.HeightAt(heights, x)
	end
	local columns = #heights
	local position = x / ArenaConfig.ColumnWidth + 0.5
	local left = math.clamp(math.floor(position), 1, columns)
	local right = math.clamp(left + 1, 1, columns)
	local t = math.clamp(position - left, 0, 1)
	local a, b = TerrainLand.Below(land[left], y), TerrainLand.Below(land[right], y)
	return a + (b - a) * t
end

-- Where something at `y` driving to `x` ends up, stepping at most `climb` up and needing `headroom` of air; nil when
-- the way is blocked.
function Terrain.Reach(heights: Heights, x: number, y: number, climb: number, headroom: number): number?
	local land = lands[heights]
	if not land then
		local ground = Terrain.HeightAt(heights, x)
		return if ground - y <= climb then ground else nil
	end
	local columns = #heights
	local position = x / ArenaConfig.ColumnWidth + 0.5
	local left = math.clamp(math.floor(position), 1, columns)
	local right = math.clamp(left + 1, 1, columns)
	local a = TerrainLand.Reach(land[left], y, climb, headroom)
	local b = TerrainLand.Reach(land[right], y, climb, headroom)
	if not a or not b then
		return nil
	end
	return a + (b - a) * math.clamp(position - left, 0, 1)
end

-- After code wrote straight into `heights` (a mound), the rock follows: built up to or cut down to each new top.
function Terrain.SyncTops(heights: Heights, first: number, last: number)
	local land = lands[heights]
	if not land then
		return
	end
	for column = math.max(1, first), math.min(#heights, last) do
		TerrainLand.SetTop(land[column], heights[column])
	end
end

-- Copies of the rock in columns `first`..`last`, to send with a blast; nil without land.
function Terrain.SliceLand(heights: Heights, first: number, last: number): { Spans }?
	local land = lands[heights]
	if not land then
		return nil
	end
	local slice = {}
	for column = first, last do
		table.insert(slice, table.clone(land[column]))
	end
	return slice
end

function Terrain.PatchLand(heights: Heights, first: number, slice: { Spans })
	local land = lands[heights]
	if not land then
		return
	end
	for offset, spans in slice do
		local column = first + offset - 1
		if land[column] then
			land[column] = spans
			heights[column] = TerrainLand.Top(spans)
		end
	end
end

-- `styleId` is one of ArenaConfig.MapStyles; nil or unknown is the default.
function Terrain.Generate(seed: number, tankCount: number, styleId: string?): Heights
	local style = styleOf(styleId)
	local layout = layouts[tankCount]
	if not layout then
		layout = buildPadsAndGaps(tankCount)
		layouts[tankCount] = layout
	end
	local rng = Random.new(seed)
	local heights = stitched(rng, style, Terrain.ColumnsFor(tankCount), layout.gaps)
	if rng:NextNumber() < 0.5 then
		TerrainSculpt.Mirror(heights)
	end
	addFeatures(rng, heights, layout.gaps)
	local relief = ArenaConfig.Relief
	TerrainSculpt.Relief(heights, relief.Min, relief.MeanLow, relief.MeanHigh)
	TerrainSculpt.Noise(heights, rng, ArenaConfig.Detail.Amplitude, ArenaConfig.Detail.Spacing)
	TerrainSculpt.SoftClamp(heights, ArenaConfig.TerrainFloor, ArenaConfig.TerrainCeiling, ArenaConfig.TerrainKnee)
	TerrainSculpt.Noise(
		heights,
		rng,
		style.roughness or ArenaConfig.Roughness,
		style.roughnessSpacing or ArenaConfig.RoughnessSpacing
	)
	TerrainSculpt.FlattenPads(
		heights,
		layout.pads,
		ArenaConfig.SpawnPadBlend,
		ArenaConfig.SpawnPadMaxTilt,
		ArenaConfig.HillMaxSlope
	)
	TerrainSculpt.Smooth(heights, style.smoothing or ArenaConfig.SurfaceSmoothing)
	TerrainSculpt.Despike(heights, ArenaConfig.NeedleStep)
	TerrainSculpt.Clamp(heights, ArenaConfig.TerrainFloor, ArenaConfig.TerrainCeiling)
	local land = landParams(style)
	if land.Enabled then
		Terrain.Attach(heights, TerrainLand.Build(heights, rng, land, layout.pads))
	end
	return heights
end

export type GroundPoint = { x: number, height: number }

-- A drawn ground instead of a generated one (the tutorial's): eased between `points` (studs, left to right), then
-- smoothed like any map.
function Terrain.FromPoints(points: { GroundPoint }): Heights
	local heights = table.create(ArenaConfig.Columns, 0)
	local segment = 1
	for column = 1, ArenaConfig.Columns do
		local x = Terrain.ColumnCenter(column)
		while points[segment + 1] and points[segment + 1].x < x do
			segment += 1
		end
		local from, to = points[segment], points[segment + 1] or points[segment]
		local span = to.x - from.x
		local t = if span > 0 then math.clamp((x - from.x) / span, 0, 1) else 0
		local eased = t * t * (3 - 2 * t)
		heights[column] = clampHeight(from.height + (to.height - from.height) * eased)
	end
	TerrainSculpt.Smooth(heights, ArenaConfig.SurfaceSmoothing)
	TerrainSculpt.Clamp(heights, ArenaConfig.TerrainFloor, ArenaConfig.TerrainCeiling)
	return heights
end

-- Linear between column centres, so a tank rolling across a column edge does not snap.
function Terrain.HeightAt(heights: Heights, x: number): number
	local columns = #heights
	local position = x / ArenaConfig.ColumnWidth + 0.5
	local left = math.clamp(math.floor(position), 1, columns)
	local right = math.clamp(left + 1, 1, columns)
	local t = math.clamp(position - left, 0, 1)
	return heights[left] + (heights[right] - heights[left]) * t
end

-- Rounds the convex rim a carve leaves: each column may only drop toward the mean of its neighbours, so
-- sheer crater walls ease into bowl shoulders while the crater floor and untouched ground stay put.
local function softenRim(heights: Heights, first: number, last: number): (number, number)
	local reach = math.max(1, math.round(ArenaConfig.CraterSoften / ArenaConfig.ColumnWidth))
	local lo, hi = math.max(1, first - reach * 2), math.min(#heights, last + reach * 2)
	local changedLo, changedHi = first, last
	for _ = 1, ArenaConfig.CraterSoftenPasses do
		local before = table.clone(heights)
		for column = lo, hi do
			local sum, count = 0, 0
			for near = math.max(1, column - reach), math.min(#heights, column + reach) do
				sum += before[near]
				count += 1
			end
			local mean = sum / count
			if mean < before[column] - 1e-6 then
				heights[column] = clampHeight(mean)
				changedLo = math.min(changedLo, column)
				changedHi = math.max(changedHi, column)
			end
		end
	end
	return changedLo, changedHi
end

-- With land the circle is cut clean out of the rock, leaving a hole or a tunnel; only the skyline's rim is softened.
local function carveLand(heights: Heights, land: Land, cx: number, cy: number, radius: number): (number?, number?)
	local first: number?
	local last: number?
	local skyline = false
	for column = Terrain.ColumnOf(heights, cx - radius), Terrain.ColumnOf(heights, cx + radius) do
		local dx = Terrain.ColumnCenter(column) - cx
		if math.abs(dx) < radius then
			local half = math.sqrt(radius * radius - dx * dx)
			if TerrainLand.Subtract(land[column], math.max(ArenaConfig.MinHeight, cy - half), cy + half) then
				local top = TerrainLand.Top(land[column])
				skyline = skyline or top ~= heights[column]
				heights[column] = top
				first = first or column
				last = column
			end
		end
	end
	if not first or not last then
		return nil, nil
	end
	if not skyline then
		return first, last
	end
	local lo, hi = softenRim(heights, first, last)
	for column = lo, hi do
		TerrainLand.SetTop(land[column], heights[column])
	end
	return math.min(first, lo), math.max(last, hi)
end

-- Removes a circle of ground. Without land, columns the circle passes through lose the chord under it, and a column
-- whose surface is above the circle just drops by the chord. Returns the first and last column that changed, or nil
-- when nothing did.
function Terrain.Carve(heights: Heights, cx: number, cy: number, radius: number): (number?, number?)
	local land = lands[heights]
	if land then
		return carveLand(heights, land, cx, cy, radius)
	end
	local first: number?
	local last: number?
	local lo = Terrain.ColumnOf(heights, cx - radius)
	local hi = Terrain.ColumnOf(heights, cx + radius)
	for column = lo, hi do
		local dx = Terrain.ColumnCenter(column) - cx
		if math.abs(dx) < radius then
			local half = math.sqrt(radius * radius - dx * dx)
			local bottom = cy - half
			local top = cy + half
			local height = heights[column]
			local carved = height
			if height > top then
				carved = height - half * 2
			elseif height > bottom then
				carved = bottom
			end
			carved = clampHeight(carved)
			if carved ~= height then
				heights[column] = carved
				first = first or column
				last = column
			end
		end
	end
	if first and last then
		return softenRim(heights, first, last)
	end
	return first, last
end

return Terrain
