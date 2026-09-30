--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TerrainProfiles = require(ReplicatedStorage.Shared.Util.TerrainShapes.TerrainProfiles)
local TerrainSculpt = require(ReplicatedStorage.Shared.Util.TerrainShapes.TerrainSculpt)

export type Heights = { number }

local Terrain = {}

local pads: { TerrainSculpt.Span }?
local gaps: { TerrainSculpt.Span }?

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
	local inset = width * ArenaConfig.SpawnInset
	local span = width - inset * 2
	local slots = table.create(count, 0)
	for index = 1, count do
		slots[index] = inset + span * (index - 0.5) / count
	end
	return slots
end

local function buildPadsAndGaps()
	local spans: { TerrainSculpt.Span } = {}
	for count = 1, RoundConfig.Party.MaxPlayers do
		for _, x in Terrain.SpawnSlots(count) do
			table.insert(spans, { lo = x - ArenaConfig.SpawnPadHalfWidth, hi = x + ArenaConfig.SpawnPadHalfWidth })
		end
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
	pads, gaps = merged, found
end

local function pickLandform(rng: Random): string
	local total = 0
	for _, landform in ArenaConfig.Landforms do
		total += landform.weight
	end
	local roll = rng:NextNumber(0, total)
	for _, landform in ArenaConfig.Landforms do
		roll -= landform.weight
		if roll <= 0 then
			return landform.id
		end
	end
	return ArenaConfig.Landforms[#ArenaConfig.Landforms].id
end

function Terrain.Landform(seed: number): string
	return pickLandform(Random.new(seed))
end

function Terrain.Generate(seed: number): Heights
	if not pads then
		buildPadsAndGaps()
	end
	local rng = Random.new(seed)
	local profile = TerrainProfiles[pickLandform(rng)]
	local heights = profile({ rng = rng, width = Terrain.Width(), gaps = gaps :: { TerrainSculpt.Span } })
	if rng:NextNumber() < 0.5 then
		TerrainSculpt.Mirror(heights)
	end
	TerrainSculpt.Clamp(heights, ArenaConfig.TerrainFloor, ArenaConfig.TerrainCeiling)
	TerrainSculpt.Noise(heights, rng, ArenaConfig.Roughness, ArenaConfig.RoughnessSpacing)
	TerrainSculpt.FlattenPads(
		heights,
		pads :: { TerrainSculpt.Span },
		ArenaConfig.SpawnPadBlend,
		ArenaConfig.SpawnPadMaxTilt
	)
	TerrainSculpt.Despike(heights, ArenaConfig.NeedleStep)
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
	return first, last
end

return Terrain
