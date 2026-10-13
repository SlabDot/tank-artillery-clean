--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local TerrainSculpt = require("@game/ReplicatedStorage/Shared/Util/Match/TerrainShapes/TerrainSculpt")

type Heights = TerrainSculpt.Heights
type Span = TerrainSculpt.Span

-- `gaps` are the stretches between spawn pads, left to right; the first and last touch the map edges.
export type Context = { rng: Random, width: number, columns: number, gaps: { Span } }
export type Profile = (context: Context) -> Heights

local MAX_SLOPE = ArenaConfig.HillMaxSlope
local SCALE = ArenaConfig.LandformScale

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

-- A random distance or height from the designed range, grown by LandformScale.
local function span(rng: Random, low: number, high: number): number
	return rng:NextNumber(low, high) * SCALE
end

local function base(context: Context, level: number, wobble: number): Heights
	local heights = TerrainSculpt.Flat(context.columns, level)
	TerrainSculpt.Noise(heights, context.rng, wobble * SCALE, span(context.rng, 90, 140))
	return heights
end

local function hill(context: Context, heights: Heights, center: number, halfWidth: number, height: number)
	TerrainSculpt.Hill(heights, center, halfWidth, height, MAX_SLOPE)
end

function TerrainProfiles.RollingHills(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, span(rng, 24, 34), 6)
	local count = rng:NextInteger(3, 5)
	for index = 1, count do
		local center = width * (index - 0.5) / count + span(rng, -25, 25)
		hill(context, heights, center, span(rng, 40, 75), span(rng, 10, 30))
	end
	return heights
end

function TerrainProfiles.BigHill(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, span(rng, 20, 28), 5)
	hill(context, heights, width / 2 + span(rng, -50, 50), span(rng, 130, 180), span(rng, 45, 62))
	for _ = 1, rng:NextInteger(1, 2) do
		hill(context, heights, rng:NextNumber(0, width), span(rng, 35, 55), span(rng, 6, 12))
	end
	return heights
end

function TerrainProfiles.TwinHills(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, span(rng, 22, 30), 5)
	for _, at in { 0.3, 0.7 } do
		local center = width * at + span(rng, -30, 30)
		hill(context, heights, center, span(rng, 55, 85), span(rng, 26, 44))
	end
	return heights
end

function TerrainProfiles.Valley(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, span(rng, 52, 64), 5)
	hill(context, heights, width / 2 + span(rng, -45, 45), span(rng, 100, 150), -span(rng, 26, 38))
	return heights
end

function TerrainProfiles.Plateau(context: Context): Heights
	local rng = context.rng
	local inner = innerGaps(context)
	-- A solo round has one pad and so no gap between pads; the plateau then spans the edge gaps around it.
	if #inner == 0 then
		inner = context.gaps
	end
	local heights = base(context, span(rng, 22, 28), 4)
	local first = rng:NextInteger(1, math.max(1, #inner - 1))
	local last = math.min(first + rng:NextInteger(1, 2), #inner)
	local left = xInside(rng, inner[first], 6)
	local right = xInside(rng, inner[last], 6)
	local lift = span(rng, 20, 30)
	local shoulder = math.max(span(rng, 26, 40), lift * 1.5 / MAX_SLOPE)
	TerrainSculpt.Plateau(heights, left, right, lift, shoulder)
	hill(context, heights, (left + right) / 2 + span(rng, -20, 20), span(rng, 30, 45), span(rng, 4, 9))
	return heights
end

function TerrainProfiles.Dunes(context: Context): Heights
	local rng = context.rng
	local heights = base(context, span(rng, 28, 36), 3)
	TerrainSculpt.Waves(heights, span(rng, 8, 13), span(rng, 100, 150), rng:NextNumber(0, math.pi * 2))
	TerrainSculpt.Waves(heights, span(rng, 3, 6), span(rng, 45, 70), rng:NextNumber(0, math.pi * 2))
	return heights
end

function TerrainProfiles.Slope(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = TerrainSculpt.Flat(context.columns, 0)
	local middle = width / 2 + span(rng, -60, 60)
	local run = span(rng, 120, 200)
	TerrainSculpt.Ramp(heights, middle - run / 2, middle + run / 2, span(rng, 20, 28), span(rng, 56, 70))
	TerrainSculpt.Noise(heights, rng, 4 * SCALE, span(rng, 70, 110))
	hill(context, heights, rng:NextNumber(0, width * 0.4), span(rng, 35, 55), span(rng, 6, 14))
	return heights
end

function TerrainProfiles.Bowl(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, span(rng, 44, 54), 4)
	local center = width / 2 + span(rng, -35, 35)
	local reach = span(rng, 80, 115)
	hill(context, heights, center, reach, -span(rng, 24, 34))
	for _, side in { -1, 1 } do
		hill(context, heights, center + side * reach * 0.95, span(rng, 22, 32), span(rng, 4, 8))
	end
	return heights
end

-- Two or three towering peaks that block flat shots, so most turns have to be lobbed high over a summit.
function TerrainProfiles.Mountains(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, span(rng, 24, 32), 5)
	local count = rng:NextInteger(2, 3)
	for index = 1, count do
		local center = width * index / (count + 1) + span(rng, -20, 20)
		hill(context, heights, center, span(rng, 45, 70), span(rng, 52, 70))
	end
	return heights
end

-- High ground on both sides of a deep gorge: whoever sits in the bottom has to lob everything up and out.
function TerrainProfiles.Canyon(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, span(rng, 30, 36), 4)
	local center = width / 2 + span(rng, -40, 40)
	hill(context, heights, center, span(rng, 40, 60), -span(rng, 26, 32))
	for _, side in { -1, 1 } do
		hill(context, heights, center + side * span(rng, 70, 95), span(rng, 25, 40), span(rng, 6, 12))
	end
	return heights
end

-- One or two towering summits that reach the sky line; only a high lob gets over.
function TerrainProfiles.Peaks(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, span(rng, 18, 24), 4)
	local count = rng:NextInteger(1, 2)
	for index = 1, count do
		local center = width * index / (count + 1) + span(rng, -25, 25)
		hill(context, heights, center, span(rng, 40, 60), span(rng, 56, 66))
		hill(context, heights, center + span(rng, -45, 45), span(rng, 20, 30), span(rng, 8, 16))
	end
	return heights
end

-- Flat-topped tables with steep walls, good cover to hide behind and high perches to shoot from.
function TerrainProfiles.Mesas(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, span(rng, 18, 24), 3)
	local count = rng:NextInteger(2, 3)
	for index = 1, count do
		local center = width * (index - 0.5) / count + span(rng, -20, 20)
		local half = span(rng, 18, 32)
		local lift = span(rng, 18, 30)
		local shoulder = math.max(span(rng, 6, 10), lift * 1.1 / MAX_SLOPE)
		TerrainSculpt.Plateau(heights, center - half, center + half, lift, shoulder)
	end
	return heights
end

-- The ground climbs in broad steps, so one side always looks down on the other.
function TerrainProfiles.Terraces(context: Context): Heights
	local rng, width = context.rng, context.width
	local heights = base(context, span(rng, 14, 20), 3)
	local steps = rng:NextInteger(2, 4)
	for index = 1, steps do
		local at = width * index / (steps + 1) + span(rng, -15, 15)
		local rise = span(rng, 10, 16)
		local run = math.max(span(rng, 10, 16), rise * 1.5 / MAX_SLOPE)
		TerrainSculpt.Ramp(heights, at - run / 2, at + run / 2, 0, rise)
	end
	return heights
end

return TerrainProfiles
