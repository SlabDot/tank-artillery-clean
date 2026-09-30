--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TerrainSculpt = require(ReplicatedStorage.Shared.Util.TerrainShapes.TerrainSculpt)

type Heights = TerrainSculpt.Heights
type Point = TerrainSculpt.Point
type Span = TerrainSculpt.Span

-- `gaps` are the stretches between spawn pads, left to right; the first and last touch the map edges.
export type Context = { rng: Random, width: number, gaps: { Span } }
export type Profile = (context: Context) -> Heights

local SHEER = 99

local TerrainProfiles: { [string]: Profile } = {}

local function gapsWiderThan(context: Context, minWidth: number, innerOnly: boolean?): { Span }
	local found = {}
	for index, gap in context.gaps do
		local edge = index == 1 or index == #context.gaps
		if gap.hi - gap.lo >= minWidth and not (innerOnly and edge) then
			table.insert(found, gap)
		end
	end
	return found
end

local function pickSome<T>(rng: Random, list: { T }, count: number): { T }
	local pool = table.clone(list)
	local picked = {}
	for _ = 1, math.min(count, #pool) do
		table.insert(picked, table.remove(pool, rng:NextInteger(1, #pool)) :: T)
	end
	return picked
end

local function steep(rng: Random, low: number, high: number): (number, number)
	return rng:NextNumber(low, high), rng:NextNumber(low, high)
end

local function xInside(rng: Random, gap: Span, margin: number): number
	local inset = math.min(margin, (gap.hi - gap.lo) / 2)
	return rng:NextNumber(gap.lo + inset, gap.hi - inset)
end

local function wobblyBase(context: Context, level: number, wobble: number): Heights
	local rng = context.rng
	local points: { Point } = {}
	for index = 0, 4 do
		table.insert(points, { x = context.width * index / 4, h = level + rng:NextNumber(-wobble, wobble) })
	end
	return TerrainSculpt.Polyline(points)
end

function TerrainProfiles.Peaks(context: Context): Heights
	local rng = context.rng
	local heights = wobblyBase(context, rng:NextNumber(22, 32), 6)
	for _, gap in pickSome(rng, gapsWiderThan(context, 24), rng:NextInteger(2, 3)) do
		local x = xInside(rng, gap, 10)
		TerrainSculpt.Raise(heights, x, x, rng:NextNumber(62, 90), steep(rng, 1.8, 3.4))
	end
	TerrainSculpt.Noise(heights, rng, 2.5, 21)
	return heights
end

function TerrainProfiles.Mesa(context: Context): Heights
	local rng = context.rng
	local wide = gapsWiderThan(context, 24)
	local heights = wobblyBase(context, rng:NextNumber(20, 28), 5)
	local first = rng:NextInteger(1, #wide - 1)
	local last = math.min(first + rng:NextInteger(1, 2), #wide)
	local left = xInside(rng, wide[first], 6)
	local right = xInside(rng, wide[last], 6)
	local top = rng:NextNumber(48, 62)
	TerrainSculpt.Raise(heights, left, right, top, steep(rng, 3.5, 6))
	if last - first == 2 and rng:NextNumber() < 0.6 then
		local x = xInside(rng, wide[first + 1], 12)
		local half = rng:NextNumber(4, 7)
		TerrainSculpt.Raise(heights, x - half, x + half, top + rng:NextNumber(8, 14), SHEER, SHEER)
	end
	local outside = if first > 1 then wide[1] else wide[#wide]
	if rng:NextNumber() < 0.6 then
		local x = xInside(rng, outside, 16)
		local half = rng:NextNumber(4, 8)
		TerrainSculpt.Raise(heights, x - half, x + half, rng:NextNumber(40, 58), steep(rng, 3, 5))
	end
	return heights
end

function TerrainProfiles.Canyon(context: Context): Heights
	local rng = context.rng
	local width = context.width
	local level = rng:NextNumber(56, 70)
	local heights = TerrainSculpt.Polyline({
		{ x = 0, h = level + rng:NextNumber(-8, 8) },
		{ x = width / 2, h = level },
		{ x = width, h = level + rng:NextNumber(-8, 8) },
	})
	TerrainSculpt.Noise(heights, rng, 3, 26)
	if rng:NextNumber() < 0.5 then
		local center = width / 2 + rng:NextNumber(-6, 6)
		local half = rng:NextNumber(12, 22)
		local floor = rng:NextNumber(14, 22)
		TerrainSculpt.Lower(heights, center - half, center + half, floor, steep(rng, 2.5, 4.5))
	else
		local x = xInside(rng, pickSome(rng, gapsWiderThan(context, 24, true), 1)[1], 8)
		local half = rng:NextNumber(3, 5)
		TerrainSculpt.Lower(heights, x - half, x + half, rng:NextNumber(14, 24), steep(rng, 3, 5))
	end
	if rng:NextNumber() < 0.6 then
		local edge = if rng:NextNumber() < 0.5 then context.gaps[1] else context.gaps[#context.gaps]
		local x = xInside(rng, edge, 14)
		local floor = level - rng:NextNumber(15, 25)
		TerrainSculpt.Lower(heights, x - 4, x + 4, floor, steep(rng, 1.5, 2.5))
	end
	return heights
end

function TerrainProfiles.Terraces(context: Context): Heights
	local rng = context.rng
	local width = context.width
	local heights
	if rng:NextNumber() < 0.55 then
		local low, high = rng:NextNumber(20, 30), rng:NextNumber(62, 74)
		heights = TerrainSculpt.Polyline({
			{ x = 0, h = low },
			{ x = width * rng:NextNumber(0.1, 0.25), h = low },
			{ x = width * rng:NextNumber(0.75, 0.9), h = high },
			{ x = width, h = high },
		})
	else
		heights = TerrainSculpt.Flat(rng:NextNumber(18, 26))
		local half = rng:NextNumber(10, 40)
		local slope = rng:NextNumber(0.35, 0.6)
		TerrainSculpt.Raise(heights, width / 2 - half, width / 2 + half, rng:NextNumber(70, 86), slope, slope)
	end
	TerrainSculpt.Terrace(heights, rng:NextNumber(9, 14), 0.12)
	return heights
end

function TerrainProfiles.TwinSpires(context: Context): Heights
	local rng = context.rng
	local heights = wobblyBase(context, rng:NextNumber(24, 34), 5)
	TerrainSculpt.Noise(heights, rng, 2, 30)
	local inner = gapsWiderThan(context, 24, true)
	local pair = rng:NextInteger(1, math.max(#inner // 2, 1))
	for _, gap in { inner[pair], inner[#inner + 1 - pair] } do
		local x = xInside(rng, gap, 12)
		local half = rng:NextNumber(3, 4.5)
		TerrainSculpt.Raise(heights, x - half, x + half, rng:NextNumber(64, 80), steep(rng, 4.5, 6))
	end
	if rng:NextNumber() < 0.3 then
		local edge = if rng:NextNumber() < 0.5 then context.gaps[1] else context.gaps[#context.gaps]
		local x = xInside(rng, edge, 18)
		TerrainSculpt.Raise(heights, x - 3, x + 3, rng:NextNumber(50, 66), steep(rng, 3.5, 5))
	end
	return heights
end

function TerrainProfiles.BigHill(context: Context): Heights
	local rng = context.rng
	local width = context.width
	local center = width / 2 + rng:NextNumber(-35, 35)
	local top = rng:NextNumber(72, 90)
	local heights = TerrainSculpt.Polyline({
		{ x = 0, h = rng:NextNumber(16, 28) },
		{ x = math.max(center - rng:NextNumber(150, 190), 1), h = rng:NextNumber(24, 36) },
		{ x = center - rng:NextNumber(70, 100), h = rng:NextNumber(44, 58) },
		{ x = center - rng:NextNumber(8, 20), h = top - rng:NextNumber(0, 6) },
		{ x = center + rng:NextNumber(8, 20), h = top },
		{ x = center + rng:NextNumber(70, 100), h = rng:NextNumber(44, 58) },
		{ x = math.min(center + rng:NextNumber(150, 190), width - 1), h = rng:NextNumber(24, 36) },
		{ x = width, h = rng:NextNumber(16, 28) },
	})
	TerrainSculpt.Noise(heights, rng, 2.5, 24)
	return heights
end

function TerrainProfiles.Valley(context: Context): Heights
	local rng = context.rng
	local width = context.width
	local center = width / 2 + rng:NextNumber(-30, 30)
	if rng:NextNumber() < 0.5 then
		local heights = TerrainSculpt.Polyline({
			{ x = 0, h = rng:NextNumber(74, 88) },
			{ x = center - rng:NextNumber(60, 100), h = rng:NextNumber(58, 72) },
			{ x = center, h = rng:NextNumber(16, 24) },
			{ x = center + rng:NextNumber(60, 100), h = rng:NextNumber(58, 72) },
			{ x = width, h = rng:NextNumber(74, 88) },
		})
		TerrainSculpt.Noise(heights, rng, 2.5, 22)
		return heights
	end
	local heights = TerrainSculpt.Polyline({
		{ x = 0, h = rng:NextNumber(62, 80) },
		{ x = width * 0.12, h = rng:NextNumber(56, 70) },
		{ x = width * 0.88, h = rng:NextNumber(56, 70) },
		{ x = width, h = rng:NextNumber(62, 80) },
	})
	local half = rng:NextNumber(40, 75)
	local floor = rng:NextNumber(18, 26)
	TerrainSculpt.Lower(heights, center - half, center + half, floor, steep(rng, 1.6, 2.8))
	TerrainSculpt.Noise(heights, rng, 2, 26)
	return heights
end

function TerrainProfiles.RollingRidge(context: Context): Heights
	local rng = context.rng
	local heights = TerrainSculpt.Flat(rng:NextNumber(32, 42))
	local waves = {}
	for _, band in { { 8, 12, 260, 360 }, { 3, 6, 110, 160 } } do
		table.insert(waves, {
			amplitude = rng:NextNumber(band[1], band[2]),
			wavelength = rng:NextNumber(band[3], band[4]),
			phase = rng:NextNumber(0, math.pi * 2),
		})
	end
	for column, height in heights do
		local x = (column - 0.5) * context.width / #heights
		for _, wave in waves do
			height += math.sin(x / wave.wavelength * math.pi * 2 + wave.phase) * wave.amplitude
		end
		heights[column] = height
	end
	local ridges = if rng:NextNumber() < 0.4 then 2 else 1
	for index, gap in pickSome(rng, gapsWiderThan(context, 24), ridges) do
		local x = xInside(rng, gap, 10)
		local rise = if index == 1 then rng:NextNumber(28, 42) else rng:NextNumber(14, 22)
		local top = TerrainSculpt.HeightNear(heights, x) + rise
		TerrainSculpt.Raise(heights, x, x, top, steep(rng, 1.6, 2.8))
	end
	return heights
end

function TerrainProfiles.CraterBowl(context: Context): Heights
	local rng = context.rng
	local width = context.width
	local heights = wobblyBase(context, rng:NextNumber(48, 60), 6)
	local bowls = {
		{ x = width / 2 + rng:NextNumber(-20, 20), radius = rng:NextNumber(45, 70), depth = rng:NextNumber(26, 38) },
	}
	if rng:NextNumber() < 0.5 then
		local edge = if rng:NextNumber() < 0.5 then context.gaps[1] else context.gaps[#context.gaps]
		table.insert(bowls, {
			x = xInside(rng, edge, 30),
			radius = rng:NextNumber(24, 34),
			depth = rng:NextNumber(16, 24),
		})
	end
	for _, bowl in bowls do
		local lip = rng:NextNumber(4, 9)
		for _, side in { -1, 1 } do
			local x = bowl.x + side * bowl.radius
			TerrainSculpt.Raise(heights, x, x, TerrainSculpt.HeightNear(heights, x) + lip, 1.2, 1.2)
		end
		TerrainSculpt.Bowl(heights, bowl.x, bowl.radius, bowl.depth)
	end
	return heights
end

function TerrainProfiles.Sawtooth(context: Context): Heights
	local rng = context.rng
	local points: { Point } = {}
	local x = 0
	local high = rng:NextNumber() < 0.5
	while x < context.width + 46 do
		table.insert(points, { x = x, h = if high then rng:NextNumber(62, 86) else rng:NextNumber(26, 40) })
		x += rng:NextNumber(28, 46)
		high = not high
	end
	local heights = TerrainSculpt.Polyline(points)
	TerrainSculpt.Noise(heights, rng, 2, 14)
	return heights
end

function TerrainProfiles.Cliffside(context: Context): Heights
	local rng = context.rng
	local width = context.width
	local low = rng:NextNumber(18, 28)
	local heights = TerrainSculpt.Polyline({ { x = 0, h = low + rng:NextNumber(-3, 3) }, { x = width, h = low } })
	local inner = gapsWiderThan(context, 24, true)
	local cliffGap = rng:NextInteger(1, #inner)
	local high = rng:NextNumber(58, 72)
	TerrainSculpt.Raise(heights, -width, xInside(rng, inner[cliffGap], 6), high, 0, rng:NextNumber(5, 8))
	if cliffGap < #inner and rng:NextNumber() < 0.6 then
		local ledge = xInside(rng, inner[rng:NextInteger(cliffGap + 1, #inner)], 6)
		TerrainSculpt.Raise(heights, -width, ledge, (high + low) / 2 + rng:NextNumber(-5, 5), 0, rng:NextNumber(3, 6))
	end
	if rng:NextNumber() < 0.4 then
		local edge = context.gaps[#context.gaps]
		local x = xInside(rng, edge, 20)
		TerrainSculpt.Raise(heights, x, x, low + rng:NextNumber(12, 20), steep(rng, 1.2, 2))
	end
	TerrainSculpt.Noise(heights, rng, 2.5, 30)
	return heights
end

return TerrainProfiles
