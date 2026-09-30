--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)

export type Heights = { number }

local Terrain = {}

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

function Terrain.Generate(seed: number): Heights
	local rng = Random.new(seed)
	local phases = {}
	for index in ArenaConfig.Octaves do
		phases[index] = rng:NextNumber(0, math.pi * 2)
	end

	local heights: Heights = table.create(ArenaConfig.Columns, 0)
	for column = 1, ArenaConfig.Columns do
		local x = Terrain.ColumnCenter(column)
		local height = ArenaConfig.BaseHeight
		for index, octave in ArenaConfig.Octaves do
			height += math.sin(x / octave.wavelength * math.pi * 2 + phases[index]) * octave.amplitude
		end
		heights[column] = clampHeight(height)
	end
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
