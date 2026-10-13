--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local TerrainProfiles = require("@game/ReplicatedStorage/Shared/Util/Match/TerrainShapes/TerrainProfiles")
local TerrainSculpt = require("@game/ReplicatedStorage/Shared/Util/Match/TerrainShapes/TerrainSculpt")

export type Heights = { number }

local Terrain = {}

type Layout = { pads: { TerrainSculpt.Span }, gaps: { TerrainSculpt.Span } }

local layouts: { [number]: Layout } = {}

local function clampHeight(height: number): number
	return math.clamp(height, ArenaConfig.MinHeight, ArenaConfig.MaxHeight)
end

function Terrain.Width(): number
	return ArenaConfig.Columns * ArenaConfig.ColumnWidth
end

function Terrain.ColumnOf(x: number): number
	return math.clamp(math.floor(x / ArenaConfig.ColumnWidth) + 1, 1, ArenaConfig.Columns)
end

function Terrain.ColumnCenter(column: number): number
	return (column - 0.5) * ArenaConfig.ColumnWidth
end

-- Where ArenaService seats `count` tanks, left to right, before any shuffle.
function Terrain.SpawnSlots(count: number): { number }
	local width = Terrain.Width()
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
	table.insert(found, { lo = cursor, hi = Terrain.Width() })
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

local function pickLandform(rng: Random, style: ArenaConfig.MapStyle?): string
	local allowed = style and style.landforms
	local pool = {}
	local total = 0
	for _, landform in ArenaConfig.Landforms do
		if not allowed or table.find(allowed, landform.id) then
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

-- `styleId` is one of ArenaConfig.MapStyles; nil or unknown is the default.
function Terrain.Generate(seed: number, tankCount: number, styleId: string?): Heights
	local style = styleOf(styleId)
	local layout = layouts[tankCount]
	if not layout then
		layout = buildPadsAndGaps(tankCount)
		layouts[tankCount] = layout
	end
	local rng = Random.new(seed)
	local profile = TerrainProfiles[pickLandform(rng, style)]
	local heights = profile({ rng = rng, width = Terrain.Width(), gaps = layout.gaps })
	if rng:NextNumber() < 0.5 then
		TerrainSculpt.Mirror(heights)
	end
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
	local columns = ArenaConfig.Columns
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

-- Removes a circle of ground. Columns the circle passes through lose the chord under it; a
-- heightmap cannot hold an overhang, so a column whose surface is above the circle just drops
-- by the chord. Returns the first and last column that changed, or nil when nothing did.
function Terrain.Carve(heights: Heights, cx: number, cy: number, radius: number): (number?, number?)
	local first: number?
	local last: number?
	local lo = Terrain.ColumnOf(cx - radius)
	local hi = Terrain.ColumnOf(cx + radius)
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
