--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)

export type Heights = { number }
export type Point = { x: number, h: number }
export type Span = { lo: number, hi: number }

local TerrainSculpt = {}

local function columnX(column: number): number
	return (column - 0.5) * ArenaConfig.ColumnWidth
end

function TerrainSculpt.Flat(level: number): Heights
	return table.create(ArenaConfig.Columns, level)
end

function TerrainSculpt.HeightNear(heights: Heights, x: number): number
	return heights[math.clamp(math.floor(x / ArenaConfig.ColumnWidth) + 1, 1, ArenaConfig.Columns)]
end

function TerrainSculpt.Polyline(points: { Point }): Heights
	table.sort(points, function(a: Point, b: Point): boolean
		return a.x < b.x
	end)
	local heights = table.create(ArenaConfig.Columns, 0)
	local segment = 1
	for column = 1, ArenaConfig.Columns do
		local x = columnX(column)
		while segment < #points - 1 and x > points[segment + 1].x do
			segment += 1
		end
		local a = points[segment]
		local b = points[math.min(segment + 1, #points)]
		local t = if b.x > a.x then math.clamp((x - a.x) / (b.x - a.x), 0, 1) else 0
		heights[column] = a.h + (b.h - a.h) * t
	end
	return heights
end

-- A flat top from left to right with straight flanks; left == right gives a sharp peak.
function TerrainSculpt.Raise(
	heights: Heights,
	left: number,
	right: number,
	top: number,
	slopeL: number,
	slopeR: number
)
	for column = 1, ArenaConfig.Columns do
		local x = columnX(column)
		local drop = if x < left then (left - x) * slopeL elseif x > right then (x - right) * slopeR else 0
		heights[column] = math.max(heights[column], top - drop)
	end
end

function TerrainSculpt.Lower(
	heights: Heights,
	left: number,
	right: number,
	floor: number,
	slopeL: number,
	slopeR: number
)
	for column = 1, ArenaConfig.Columns do
		local x = columnX(column)
		local rise = if x < left then (left - x) * slopeL elseif x > right then (x - right) * slopeR else 0
		heights[column] = math.min(heights[column], floor + rise)
	end
end

function TerrainSculpt.Bowl(heights: Heights, center: number, radius: number, depth: number)
	for column = 1, ArenaConfig.Columns do
		local t = (columnX(column) - center) / radius
		if math.abs(t) < 1 then
			heights[column] -= depth * math.sqrt(1 - t * t)
		end
	end
end

-- Value noise joined by straight lines: faceted like rock rather than smooth like a sine.
function TerrainSculpt.Noise(heights: Heights, rng: Random, amplitude: number, spacing: number)
	local width = ArenaConfig.Columns * ArenaConfig.ColumnWidth
	local knots = table.create(math.ceil(width / spacing) + 2, 0)
	for index = 1, #knots do
		knots[index] = rng:NextNumber(-amplitude, amplitude)
	end
	for column = 1, ArenaConfig.Columns do
		local position = columnX(column) / spacing + 1
		local index = math.floor(position)
		local t = position - index
		heights[column] += knots[index] + (knots[index + 1] - knots[index]) * t
	end
end

-- Snaps height to steps; the top `riser` fraction of each step becomes a steep straight riser.
function TerrainSculpt.Terrace(heights: Heights, step: number, riser: number)
	for column = 1, ArenaConfig.Columns do
		local scaled = heights[column] / step
		local level = math.floor(scaled)
		heights[column] = (level + math.clamp((scaled - level - (1 - riser)) / riser, 0, 1)) * step
	end
end

function TerrainSculpt.Mirror(heights: Heights)
	local count = #heights
	for column = 1, count // 2 do
		heights[column], heights[count + 1 - column] = heights[count + 1 - column], heights[column]
	end
end

function TerrainSculpt.Clamp(heights: Heights, low: number, high: number)
	for column, height in heights do
		heights[column] = math.clamp(height, low, high)
	end
end

-- Each pad becomes a straight line fitted to the ground under it (tilt capped), then blends back out.
function TerrainSculpt.FlattenPads(heights: Heights, pads: { Span }, blend: number, maxTilt: number)
	local original = table.clone(heights)
	for _, pad in pads do
		local n, sumX, sumY, sumXX, sumXY = 0, 0, 0, 0, 0
		for column = 1, ArenaConfig.Columns do
			local x = columnX(column)
			if x >= pad.lo and x <= pad.hi then
				local y = original[column]
				n += 1
				sumX += x
				sumY += y
				sumXX += x * x
				sumXY += x * y
			end
		end
		if n > 0 then
			local meanX, meanY = sumX / n, sumY / n
			local variance = sumXX / n - meanX * meanX
			local tilt = if variance > 1e-6 then (sumXY / n - meanX * meanY) / variance else 0
			tilt = math.clamp(tilt, -maxTilt, maxTilt)
			for column = 1, ArenaConfig.Columns do
				local x = columnX(column)
				local outside = math.max(pad.lo - x, x - pad.hi, 0)
				if outside < blend then
					local level = meanY + tilt * (math.clamp(x, pad.lo, pad.hi) - meanX)
					heights[column] = level + (original[column] - level) * (outside / blend)
				end
			end
		end
	end
end

function TerrainSculpt.Despike(heights: Heights, maxStep: number)
	for column = 2, #heights - 1 do
		local left, right = heights[column - 1], heights[column + 1]
		local cap = math.max(left, right) + maxStep
		local floor = math.min(left, right) - maxStep
		heights[column] = math.clamp(heights[column], floor, cap)
	end
end

return TerrainSculpt
