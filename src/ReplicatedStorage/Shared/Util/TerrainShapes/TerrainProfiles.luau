--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local TerrainSculpt = require(ReplicatedStorage.Shared.Util.TerrainShapes.TerrainSculpt)

type Heights = TerrainSculpt.Heights
type Span = TerrainSculpt.Span

-- `gaps` are the stretches between spawn pads, left to right; the first and last touch the map edges.
export type Context = { rng: Random, width: number, gaps: { Span } }
export type Profile = (context: Context) -> Heights

local MAX_SLOPE = ArenaConfig.HillMaxSlope

local TerrainProfiles: { [string]: Profile } = {}

local function innerGaps(context: Context): { Span }
	local found = {}
	for index, gap in context.gaps do
		if index > 1 and index < #context.gaps then
			table.insert(found, gap)
		end
	end
	return found
end

local function xInside(rng: Random, gap: Span, margin: number): number
	local inset = math.min(margin, (gap.hi - gap.lo) / 2)
	return rng:NextNumber(gap.lo + inset, gap.hi - inset)
end

local function base(context: Context, level: number, wobble: number): Heights
	local heights = TerrainSculpt.Flat(level)
	TerrainSculpt.Noise(heights, context.rng, wobble, context.rng:NextNumber(90, 140))
	return heights
end

local function hill(context: Context, heights: Heights, center: number, halfWidth: number, height: number)
	TerrainSculpt.Hill(heights, center, halfWidth, height, MAX_SLOPE)
end

function TerrainProfiles.RollingHills(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, rng:NextNumber(24, 34), 6)
	local count = rng:NextInteger(3, 5)
	for index = 1, count do
		local center = width * (index - 0.5) / count + rng:NextNumber(-25, 25)
		hill(context, heights, center, rng:NextNumber(40, 75), rng:NextNumber(10, 30))
	end
	return heights
end

function TerrainProfiles.BigHill(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, rng:NextNumber(20, 28), 5)
	hill(context, heights, width / 2 + rng:NextNumber(-50, 50), rng:NextNumber(130, 180), rng:NextNumber(34, 50))
	for _ = 1, rng:NextInteger(1, 2) do
		hill(context, heights, rng:NextNumber(0, width), rng:NextNumber(35, 55), rng:NextNumber(6, 12))
	end
	return heights
end

function TerrainProfiles.TwinHills(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, rng:NextNumber(22, 30), 5)
	for _, at in { 0.3, 0.7 } do
		local center = width * at + rng:NextNumber(-30, 30)
		hill(context, heights, center, rng:NextNumber(55, 85), rng:NextNumber(26, 44))
	end
	return heights
end

function TerrainProfiles.Valley(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, rng:NextNumber(52, 64), 5)
	hill(context, heights, width / 2 + rng:NextNumber(-45, 45), rng:NextNumber(100, 150), -rng:NextNumber(26, 38))
	return heights
end

function TerrainProfiles.Plateau(context: Context): Heights
	local rng = context.rng
	local inner = innerGaps(context)
	local heights = base(context, rng:NextNumber(22, 28), 4)
	local first = rng:NextInteger(1, math.max(1, #inner - 1))
	local last = math.min(first + rng:NextInteger(1, 2), #inner)
	local left = xInside(rng, inner[first], 6)
	local right = xInside(rng, inner[last], 6)
	local lift = rng:NextNumber(20, 30)
	local shoulder = math.max(rng:NextNumber(26, 40), lift * 1.5 / MAX_SLOPE)
	TerrainSculpt.Plateau(heights, left, right, lift, shoulder)
	hill(context, heights, (left + right) / 2 + rng:NextNumber(-20, 20), rng:NextNumber(30, 45), rng:NextNumber(4, 9))
	return heights
end

function TerrainProfiles.Dunes(context: Context): Heights
	local rng = context.rng
	local heights = base(context, rng:NextNumber(28, 36), 3)
	TerrainSculpt.Waves(heights, rng:NextNumber(8, 13), rng:NextNumber(100, 150), rng:NextNumber(0, math.pi * 2))
	TerrainSculpt.Waves(heights, rng:NextNumber(3, 6), rng:NextNumber(45, 70), rng:NextNumber(0, math.pi * 2))
	return heights
end

function TerrainProfiles.Slope(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = TerrainSculpt.Flat(0)
	local middle = width / 2 + rng:NextNumber(-60, 60)
	local run = rng:NextNumber(120, 200)
	TerrainSculpt.Ramp(heights, middle - run / 2, middle + run / 2, rng:NextNumber(20, 28), rng:NextNumber(56, 70))
	TerrainSculpt.Noise(heights, rng, 4, rng:NextNumber(70, 110))
	hill(context, heights, rng:NextNumber(0, width * 0.4), rng:NextNumber(35, 55), rng:NextNumber(6, 14))
	return heights
end

function TerrainProfiles.Bowl(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, rng:NextNumber(44, 54), 4)
	local center = width / 2 + rng:NextNumber(-35, 35)
	local reach = rng:NextNumber(80, 115)
	hill(context, heights, center, reach, -rng:NextNumber(24, 34))
	for _, side in { -1, 1 } do
		hill(context, heights, center + side * reach * 0.95, rng:NextNumber(22, 32), rng:NextNumber(4, 8))
	end
	return heights
end

return TerrainProfiles
