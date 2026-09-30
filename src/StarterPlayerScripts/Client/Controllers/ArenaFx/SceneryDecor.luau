--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local FxQuality = require(script.Parent.FxQuality)
local SceneryContext = require(script.Parent.SceneryContext)
local SceneryParts = require(script.Parent.SceneryParts)

local DECOR = SceneryConfig.Scenery.Decor
local WHITE = Color3.new(1, 1, 1)
local CACTUS_BLOOM = Color3.fromRGB(255, 120, 160)
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)
local PINE_TIERS = { 6, 4.6, 3.2, 1.8 }
local PLACE_TRIES_PER_ITEM = 5

type Item = { x: number, baseY: number, model: Model }
type Builder = (model: Model, base: Vector3, scale: number, theme: SceneryConfig.Theme, rng: Random) -> ()

local SceneryDecor = {}

local items: { Item } = {}
local heights: Terrain.Heights = {}

local function at(position: Vector3): CFrame
	return CFrame.new(position)
end

local function buildTree(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	SceneryParts.Part("Trunk", Vector3.new(1.1, 5, 1.1) * s, theme.trunk, at(base + Vector3.new(0, 2.5 * s, 0)), model)
	local leaf = theme.leaf[rng:NextInteger(1, #theme.leaf)]
	SceneryParts.Blob("Canopy", Vector3.new(6, 5, 3.4) * s, leaf, at(base + Vector3.new(0, 6.3 * s, 0)), model)
	local crown = SceneryParts.Jitter(leaf, rng, 0.06)
	local crownAt = at(base + Vector3.new(0.6 * s, 8.8 * s, 0.3))
	SceneryParts.Blob("Canopy", Vector3.new(4.4, 3.6, 2.8) * s, crown, crownAt, model)
	local tuft = leaf:Lerp(WHITE, 0.12)
	local tuftAt = at(base + Vector3.new(-1.6 * s, 7.4 * s, 0.6))
	SceneryParts.Blob("Canopy", Vector3.new(3.2, 2.6, 2.6) * s, tuft, tuftAt, model)
end

local function buildPine(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, _rng: Random)
	SceneryParts.Part("Trunk", Vector3.new(0.9, 3, 0.9) * s, theme.trunk, at(base + Vector3.new(0, 1.5 * s, 0)), model)
	for tier, tierWidth in PINE_TIERS do
		local color = theme.leaf[(tier - 1) % #theme.leaf + 1]
		local position = base + Vector3.new(0, (2.6 + (tier - 1) * 1.8) * s, 0)
		SceneryParts.Part("Tier", Vector3.new(tierWidth, 1.8, 1.8) * s, color, at(position), model)
	end
end

local function buildCactus(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	local color = theme.leaf[rng:NextInteger(1, #theme.leaf)]
	local cylinder: SceneryParts.Look = { shape = Enum.PartType.Cylinder }
	local function column(name: string, height: number, diameter: number, offset: Vector3)
		local size = Vector3.new(height, diameter, diameter) * s
		SceneryParts.Part(name, size, color, at(base + offset * s) * UPRIGHT, model, cylinder)
	end
	column("Stem", 7, 1.8, Vector3.new(0, 3.5, 0))
	for _, side in { -1, 1 } do
		local elbowAt = at(base + Vector3.new(side * 1.3, 2.8, 0) * s)
		SceneryParts.Part("Elbow", Vector3.new(1.9, 1, 1) * s, color, elbowAt, model)
		column("Arm", 3.2, 1.1, Vector3.new(side * 2.2, 4.1, 0))
	end
	SceneryParts.Ball("Bloom", 0.9 * s, CACTUS_BLOOM, base + Vector3.new(0, 7.1, 0) * s, model)
end

local function buildRock(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	local color = SceneryParts.Jitter(theme.rock, rng, 0.06)
	local tilt = CFrame.Angles(0, 0, rng:NextNumber(-0.3, 0.3))
	SceneryParts.Blob("Boulder", Vector3.new(3, 2, 2.4) * s, color, at(base + Vector3.new(0, 0.7 * s, 0)) * tilt, model)
	local pebble = SceneryParts.Jitter(color, rng, 0.04)
	local pebbleAt = at(base + Vector3.new(2 * s, 0.3 * s, 0.4))
	SceneryParts.Blob("Pebble", Vector3.new(1.5, 1.1, 1.4) * s, pebble, pebbleAt, model)
end

local BUILDERS: { [string]: Builder } = {
	tree = buildTree,
	pine = buildPine,
	cactus = buildCactus,
	rock = buildRock,
}
local MODEL_NAMES: { [string]: string } = {
	tree = "Tree",
	pine = "Pine",
	cactus = "Cactus",
	rock = "Rock",
}

local function isClear(placed: { number }, x: number): boolean
	for _, other in placed do
		if math.abs(other - x) < DECOR.BackMinGap then
			return false
		end
	end
	return true
end

local function buildBack(context: SceneryContext.Context, folder: Folder)
	local rng, theme = context.rng, context.theme
	local placed: { number } = {}
	local tries = 0
	while #placed < DECOR.BackCount and tries < DECOR.BackCount * PLACE_TRIES_PER_ITEM do
		tries += 1
		local x = rng:NextNumber(DECOR.EdgeMargin, context.width - DECOR.EdgeMargin)
		if isClear(placed, x) then
			table.insert(placed, x)
			local baseY = Terrain.HeightAt(heights, x) - DECOR.Sink
			local z = rng:NextNumber(DECOR.BackZMin, DECOR.BackZMax)
			local scale = rng:NextNumber(DECOR.BackScaleMin, DECOR.BackScaleMax)
			local kind = theme.decor[rng:NextInteger(1, #theme.decor)]
			local model = SceneryParts.Model(MODEL_NAMES[kind] or kind, folder)
			BUILDERS[kind](model, SceneryContext.World(context, x, baseY, z), scale, theme, rng)
			table.insert(items, { x = x, baseY = baseY, model = model })
		end
	end
end

local function buildTuft(context: SceneryContext.Context, folder: Folder, flowers: { Color3 }?)
	local rng = context.rng
	local x = rng:NextNumber(DECOR.EdgeMargin / 2, context.width - DECOR.EdgeMargin / 2)
	local baseY = Terrain.HeightAt(heights, x)
	local tall = rng:NextNumber(0.7, DECOR.FrontMaxHeight)
	local z = DECOR.FrontZ + rng:NextNumber(-0.3, 0.3)
	local bladeColor = SceneryParts.Jitter(context.theme.tuft, rng, 0.07)
	local model = SceneryParts.Model("Tuft", folder)
	local lean = CFrame.Angles(0, 0, rng:NextNumber(-0.4, 0.4))
	local bladeAt = at(SceneryContext.World(context, x, baseY + tall / 2 - 0.1, z)) * lean
	SceneryParts.Part("Blade", Vector3.new(0.35, tall, 0.3), bladeColor, bladeAt, model)
	if flowers and #flowers > 0 and rng:NextNumber() < DECOR.FlowerChance then
		local color = flowers[rng:NextInteger(1, #flowers)]
		SceneryParts.Ball("Flower", 0.6, color, SceneryContext.World(context, x, baseY + tall, z + 0.2), model)
	end
	table.insert(items, { x = x, baseY = baseY, model = model })
end

function SceneryDecor.Build(context: SceneryContext.Context, terrainHeights: Terrain.Heights)
	heights = terrainHeights
	local folder = SceneryParts.Folder("Decor", context.root)
	buildBack(context, SceneryParts.Folder("Back", folder))
	local front = SceneryParts.Folder("Front", folder)
	local flowers = DECOR.FlowerColors[context.theme.name]
	for _ = 1, FxQuality.Count(context.quality, DECOR.FrontCount) do
		buildTuft(context, front, flowers)
	end
end

function SceneryDecor.Prune(first: number, last: number)
	local lowX = (first - 1) * ArenaConfig.ColumnWidth - DECOR.EdgeMargin
	local highX = last * ArenaConfig.ColumnWidth + DECOR.EdgeMargin
	for index = #items, 1, -1 do
		local item = items[index]
		local inBlast = item.x >= lowX and item.x <= highX
		if inBlast and Terrain.HeightAt(heights, item.x) < item.baseY - DECOR.DropTolerance then
			item.model:Destroy()
			table.remove(items, index)
		end
	end
end

function SceneryDecor.Clear()
	table.clear(items)
	heights = {}
end

return SceneryDecor
