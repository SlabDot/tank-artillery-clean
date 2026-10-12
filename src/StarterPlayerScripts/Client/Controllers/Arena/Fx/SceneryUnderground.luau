--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local FxQuality = require(script.Parent:WaitForChild("FxQuality"))
local SceneryBuried = require(script.Parent:WaitForChild("SceneryBuried"))
local SceneryContext = require(script.Parent:WaitForChild("SceneryContext"))
local SceneryParts = require(script.Parent:WaitForChild("SceneryParts"))
local SceneryView = require(script.Parent:WaitForChild("SceneryView"))

local UNDER = SceneryConfig.Scenery.Underground
local TAU = math.pi * 2
local EDGE_MARGIN = 8
local PLACE_TRIES_PER_ITEM = 6
local PULSE = 0.45

type Spot = { x: number, y: number }
type Glow = { part: BasePart, base: number, phase: number, x: number }

local SceneryUnderground = {}

local glows: { Glow } = {}

local function isClear(placed: { Spot }, x: number, y: number): boolean
	for _, spot in placed do
		if math.abs(spot.x - x) < UNDER.MinGap and math.abs(spot.y - y) < UNDER.MinGap then
			return false
		end
	end
	return true
end

-- Everything sits below y = 0, where no crater can ever reach, so it never needs repainting.
local function depthFor(kind: string, scale: number, rng: Random): number
	local top = UNDER.TopGap + SceneryBuried.Reach * scale
	local bottom = if kind == "root" then math.max(top, UNDER.RootDepth) else UNDER.Bottom
	return -rng:NextNumber(top, bottom)
end

local function remember(parts: { BasePart }?, x: number, rng: Random)
	if not parts then
		return
	end
	for _, part in parts do
		table.insert(glows, { part = part, base = part.Transparency, phase = rng:NextNumber(0, TAU), x = x })
	end
end

function SceneryUnderground.Build(context: SceneryContext.Context)
	local theme, rng = context.theme, context.rng
	local kinds = theme.buried
	if #kinds == 0 then
		return
	end
	local folder = SceneryParts.Folder("Underground", context.root)
	local wanted = FxQuality.Count(context.quality, UNDER.Count)
	local placed: { Spot } = {}
	local tries = 0
	while #placed < wanted and tries < wanted * PLACE_TRIES_PER_ITEM do
		tries += 1
		local kind = kinds[rng:NextInteger(1, #kinds)]
		local scale = rng:NextNumber(UNDER.ScaleMin, UNDER.ScaleMax)
		local x = rng:NextNumber(EDGE_MARGIN, context.width - EDGE_MARGIN)
		local y = depthFor(kind, scale, rng)
		local builder = SceneryBuried.Builders[kind]
		if builder and isClear(placed, x, y) then
			table.insert(placed, { x = x, y = y })
			local model = SceneryParts.Model(kind, folder)
			remember(builder(model, SceneryContext.World(context, x, y, UNDER.Z), scale, theme, rng), x, rng)
		end
	end
end

function SceneryUnderground.Step(clock: number)
	for _, glow in glows do
		if SceneryView.Sees(glow.x, UNDER.Z, 0) then
			local wave = 0.5 + 0.5 * math.sin(clock * UNDER.GlowSpeed + glow.phase)
			glow.part.Transparency = glow.base + (1 - glow.base) * PULSE * wave
		end
	end
end

function SceneryUnderground.Clear()
	table.clear(glows)
end

return SceneryUnderground
