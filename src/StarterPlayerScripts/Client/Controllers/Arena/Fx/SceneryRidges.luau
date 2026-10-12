--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local SceneryContext = require(script.Parent:WaitForChild("SceneryContext"))
local SceneryParts = require(script.Parent:WaitForChild("SceneryParts"))

local SCENERY = SceneryConfig.Scenery
local RIDGES = SCENERY.Ridges
local TAU = math.pi * 2
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local SEAM = 0.1
local FLAT = 0.05
local LAYER_NAMES = { "Far", "Middle", "Near" }
local FACE_RISING = CFrame.Angles(0, math.pi / 2, 0)
local FACE_FALLING = CFrame.Angles(0, -math.pi / 2, 0)

type Shape = { peak: number, floor: number, p1: number, p2: number, p3: number, scale: number }
type Paint = { fill: Color3, lit: Color3, shaded: Color3 }
type Layer = { folder: Folder, z: number, paint: Paint }

local SceneryRidges = {}

local function heightAt(x: number, shape: Shape): number
	local n = 0.45
		+ 0.35 * (1 - math.abs(math.sin(x / shape.scale + shape.p1)))
		+ 0.15 * math.sin(x / 29 + shape.p2)
		+ 0.05 * math.sin(x / 13 + shape.p3)
	return math.max(shape.floor, shape.peak * n)
end

local function sampleOutline(width: number, step: number, shape: Shape): ({ number }, { number })
	local xs, ys = {}, {}
	local x = -SCENERY.Overhang
	table.insert(xs, x)
	table.insert(ys, heightAt(x, shape))
	while x < width + SCENERY.Overhang do
		x += step
		table.insert(xs, x)
		table.insert(ys, heightAt(x, shape))
	end
	return xs, ys
end

local function isStraight(xs: { number }, ys: { number }, first: number, last: number, tolerance: number): boolean
	local run = xs[last] - xs[first]
	for index = first + 1, last - 1 do
		local along = (xs[index] - xs[first]) / run
		local line = ys[first] + (ys[last] - ys[first]) * along
		if math.abs(line - ys[index]) > tolerance then
			return false
		end
	end
	return true
end

-- Neighbouring columns that already lie on one straight slope become a single fill + wedge pair.
local function simplify(xs: { number }, ys: { number }, tolerance: number): { number }
	local kept = { 1 }
	local first = 1
	while first < #xs do
		local last = first + 1
		while last < #xs and isStraight(xs, ys, first, last + 1, tolerance) do
			last += 1
		end
		table.insert(kept, last)
		first = last
	end
	return kept
end

local function buildSpan(
	layer: Layer,
	context: SceneryContext.Context,
	left: number,
	right: number,
	leftY: number,
	rightY: number
)
	local bottom = RIDGES.Bottom
	local low, high = math.min(leftY, rightY), math.max(leftY, rightY)
	local centerX = (left + right) / 2
	local span = right - left + SEAM
	local fillSize = Vector3.new(span, low - bottom, RIDGES.Thickness)
	local fillAt = SceneryContext.World(context, centerX, (low + bottom) / 2, layer.z)
	SceneryParts.Part("Fill", fillSize, layer.paint.fill, CFrame.new(fillAt), layer.folder)
	if high - low <= FLAT then
		return
	end
	local rising = rightY > leftY
	local slopeAt = SceneryContext.World(context, centerX, (low + high) / 2, layer.z)
	SceneryParts.Wedge(
		"Slope",
		Vector3.new(RIDGES.Thickness, high - low, span),
		if rising then layer.paint.lit else layer.paint.shaded,
		CFrame.new(slopeAt) * (if rising then FACE_RISING else FACE_FALLING),
		layer.folder
	)
end

local function paintFor(context: SceneryContext.Context, index: number): Paint
	local theme = context.theme
	local fill = theme.ridges[index]:Lerp(theme.skyBottom, RIDGES.Haze[index])
	return {
		fill = fill,
		lit = fill:Lerp(WHITE, RIDGES.Shade),
		shaded = fill:Lerp(BLACK, RIDGES.Shade * 0.5),
	}
end

local function buildLayer(context: SceneryContext.Context, parent: Folder, index: number)
	local rng = context.rng
	local shape: Shape = {
		peak = RIDGES.PeakHeights[index] * context.theme.ridgeScale,
		floor = RIDGES.Floor * context.theme.ridgeScale,
		p1 = rng:NextNumber(0, TAU),
		p2 = rng:NextNumber(0, TAU),
		p3 = rng:NextNumber(0, TAU),
		scale = rng:NextNumber(55, 95),
	}
	local layer: Layer = {
		folder = SceneryParts.Folder(LAYER_NAMES[index] or `Layer{index}`, parent),
		z = -RIDGES.Depths[index],
		paint = paintFor(context, index),
	}
	local tolerance = RIDGES.MergeTolerance[index] * (if context.quality.low then RIDGES.LowMergeScale else 1)
	local xs, ys = sampleOutline(context.width, RIDGES.ColumnWidths[index], shape)
	local kept = simplify(xs, ys, tolerance)
	for slot = 1, #kept - 1 do
		local a, b = kept[slot], kept[slot + 1]
		buildSpan(layer, context, xs[a], xs[b], ys[a], ys[b])
	end
end

function SceneryRidges.Build(context: SceneryContext.Context)
	local folder = SceneryParts.Folder("Ridges", context.root)
	for _, index in context.theme.ridgeLayers do
		if RIDGES.Depths[index] then
			buildLayer(context, folder, index)
		end
	end
end

return SceneryRidges
