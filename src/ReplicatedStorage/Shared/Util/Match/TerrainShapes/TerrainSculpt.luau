--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")

export type Heights = { number }
export type Span = { lo: number, hi: number }

local TerrainSculpt = {}

local function columnX(column: number): number
	return (column - 0.5) * ArenaConfig.ColumnWidth
end

local function smoothstep(t: number): number
	local clamped = math.clamp(t, 0, 1)
	return clamped * clamped * (3 - 2 * clamped)
end

function TerrainSculpt.Flat(columns: number, level: number): Heights
	return table.create(columns, level)
end

-- Adds a raised-cosine bump (negative height digs a dip). Its sides never get steeper than `maxSlope`:
-- a bump that would be too narrow for its height is widened instead, so nothing reads as a spike.
function TerrainSculpt.Hill(
	heights: Heights,
	center: number,
	halfWidth: number,
	height: number,
	maxSlope: number
)
	local reach = math.max(halfWidth, math.pi * math.abs(height) / (2 * maxSlope))
	for column = 1, #heights do
		local t = (columnX(column) - center) / reach
		if math.abs(t) < 1 then
			heights[column] += height * (0.5 + 0.5 * math.cos(math.pi * t))
		end
	end
end

-- Lifts everything between `left` and `right` by `height`, easing in and out over `shoulder` studs each side.
function TerrainSculpt.Plateau(heights: Heights, left: number, right: number, height: number, shoulder: number)
	for column = 1, #heights do
		local x = columnX(column)
		local rise = math.min(smoothstep((x - left + shoulder) / shoulder), smoothstep((right + shoulder - x) / shoulder))
		heights[column] += height * rise
	end
end

-- Eases from `low` at `from` to `high` at `to`; flat beyond both ends.
function TerrainSculpt.Ramp(heights: Heights, from: number, to: number, low: number, high: number)
	for column = 1, #heights do
		heights[column] += low + (high - low) * smoothstep((columnX(column) - from) / (to - from))
	end
end

function TerrainSculpt.Waves(heights: Heights, amplitude: number, wavelength: number, phase: number)
	for column = 1, #heights do
		heights[column] += amplitude * math.sin(columnX(column) / wavelength * math.pi * 2 + phase)
	end
end

-- Value noise eased between knots, so it rolls gently instead of kinking.
function TerrainSculpt.Noise(heights: Heights, rng: Random, amplitude: number, spacing: number)
	local width = #heights * ArenaConfig.ColumnWidth
	local knots = table.create(math.ceil(width / spacing) + 2, 0)
	for index = 1, #knots do
		knots[index] = rng:NextNumber(-amplitude, amplitude)
	end
	for column = 1, #heights do
		local position = columnX(column) / spacing + 1
		local index = math.floor(position)
		local t = smoothstep(position - index)
		heights[column] += knots[index] + (knots[index + 1] - knots[index]) * t
	end
end

-- Stretches the ground about its average until it spans at least `minRelief`, then shifts it so the average sits
-- between `meanLow` and `meanHigh`.
function TerrainSculpt.Relief(heights: Heights, minRelief: number, meanLow: number, meanHigh: number)
	local low, high, sum = math.huge, -math.huge, 0
	for _, height in heights do
		low = math.min(low, height)
		high = math.max(high, height)
		sum += height
	end
	local mean = sum / #heights
	local stretch = if high - low > 1e-3 then math.max(1, minRelief / (high - low)) else 1
	local shift = math.clamp(mean, meanLow, meanHigh) - mean
	for column, height in heights do
		heights[column] = mean + (height - mean) * stretch + shift
	end
end

function TerrainSculpt.Mirror(heights: Heights)
	local count = #heights
	for column = 1, count // 2 do
		heights[column], heights[count + 1 - column] = heights[count + 1 - column], heights[column]
	end
end

-- Like Clamp, but heights ease into the limits over `knee` studs, so a tall hill keeps a rounded top.
function TerrainSculpt.SoftClamp(heights: Heights, low: number, high: number, knee: number)
	for column, height in heights do
		if height > high - knee then
			height = high - knee * math.exp(-(height - (high - knee)) / knee)
		elseif height < low + knee then
			height = low + knee * math.exp((height - (low + knee)) / knee)
		end
		heights[column] = height
	end
end

-- Three box blurs, close to a gaussian over `reach` studs: rounds every kink while keeping broad shapes.
function TerrainSculpt.Smooth(heights: Heights, reach: number)
	local radius = math.max(1, math.round(reach / ArenaConfig.ColumnWidth))
	local count = #heights
	for _ = 1, 3 do
		local before = table.clone(heights)
		for column = 1, count do
			local sum = 0
			for near = column - radius, column + radius do
				sum += before[math.clamp(near, 1, count)]
			end
			heights[column] = sum / (radius * 2 + 1)
		end
	end
end

function TerrainSculpt.Clamp(heights: Heights, low: number, high: number)
	for column, height in heights do
		heights[column] = math.clamp(height, low, high)
	end
end

local function heightAt(heights: Heights, x: number): number
	local position = math.clamp(x / ArenaConfig.ColumnWidth + 0.5, 1, #heights)
	local left = math.floor(position)
	local right = math.min(left + 1, #heights)
	return heights[left] + (heights[right] - heights[left]) * (position - left)
end

-- Widens a pad's blend on one side until easing from the pad edge to the ground there stays under maxSlope,
-- so a pad cut into a hillside slopes back up instead of leaving a cliff. Never reaches past `limit`.
local function blendWidth(
	original: Heights,
	edge: number,
	direction: number,
	level: number,
	minimum: number,
	limit: number,
	maxSlope: number
): number
	local width = minimum
	for _ = 1, 8 do
		local drop = math.abs(heightAt(original, edge + direction * width) - level)
		local needed = math.min(drop * 1.5 / maxSlope, limit)
		if needed <= width then
			break
		end
		width = needed
	end
	return math.max(minimum, math.min(width, limit))
end

-- Each pad becomes a straight line fitted to the ground under it (tilt capped), then eases back out.
function TerrainSculpt.FlattenPads(heights: Heights, pads: { Span }, blend: number, maxTilt: number, maxSlope: number)
	local original = table.clone(heights)
	local width = #heights * ArenaConfig.ColumnWidth
	for index, pad in pads do
		local before, after = pads[index - 1], pads[index + 1]
		local roomLeft = if before then (pad.lo - before.hi) / 2 else pad.lo
		local roomRight = if after then (after.lo - pad.hi) / 2 else width - pad.hi
		local n, sumX, sumY, sumXX, sumXY = 0, 0, 0, 0, 0
		for column = 1, #heights do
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
			local leftLevel = meanY + tilt * (pad.lo - meanX)
			local rightLevel = meanY + tilt * (pad.hi - meanX)
			local leftBlend = blendWidth(original, pad.lo, -1, leftLevel, blend, math.max(blend, roomLeft), maxSlope)
			local rightBlend = blendWidth(original, pad.hi, 1, rightLevel, blend, math.max(blend, roomRight), maxSlope)
			for column = 1, #heights do
				local x = columnX(column)
				local level = meanY + tilt * (math.clamp(x, pad.lo, pad.hi) - meanX)
				if x < pad.lo and pad.lo - x < leftBlend then
					heights[column] = level + (original[column] - level) * smoothstep((pad.lo - x) / leftBlend)
				elseif x > pad.hi and x - pad.hi < rightBlend then
					heights[column] = level + (original[column] - level) * smoothstep((x - pad.hi) / rightBlend)
				elseif x >= pad.lo and x <= pad.hi then
					heights[column] = level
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
