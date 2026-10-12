--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Match.ArenaConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Match.Terrain)
local FxQuality = require(script.Parent:WaitForChild("FxQuality"))
local SceneryContext = require(script.Parent:WaitForChild("SceneryContext"))
local SceneryParts = require(script.Parent:WaitForChild("SceneryParts"))
local SceneryPlants = require(script.Parent:WaitForChild("SceneryPlants"))

local DECOR = SceneryConfig.Scenery.Decor
local PLACE_TRIES_PER_ITEM = 5

type Item = { x: number, baseY: number, model: Model }

local SceneryDecor = {}

local items: { Item } = {}
local heights: Terrain.Heights = {}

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
	if #theme.decor == 0 then
		return
	end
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
			local model = SceneryParts.Model(string.upper(kind:sub(1, 1)) .. kind:sub(2), folder)
			SceneryPlants.Builders[kind](model, SceneryContext.World(context, x, baseY, z), scale, theme, rng)
			table.insert(items, { x = x, baseY = baseY, model = model })
		end
	end
end

local function buildTuft(context: SceneryContext.Context, folder: Folder, flowers: { Color3 })
	local rng = context.rng
	local x = rng:NextNumber(DECOR.EdgeMargin / 2, context.width - DECOR.EdgeMargin / 2)
	local baseY = Terrain.HeightAt(heights, x)
	local tall = rng:NextNumber(0.7, DECOR.FrontMaxHeight)
	local z = DECOR.FrontZ + rng:NextNumber(-0.3, 0.3)
	local bladeColor = SceneryParts.Jitter(context.theme.grass, rng, 0.07)
	local model = SceneryParts.Model("Tuft", folder)
	local lean = CFrame.Angles(0, 0, rng:NextNumber(-0.4, 0.4))
	local bladeAt = CFrame.new(SceneryContext.World(context, x, baseY + tall / 2 - 0.1, z)) * lean
	SceneryParts.Part("Blade", Vector3.new(0.35, tall, 0.3), bladeColor, bladeAt, model)
	if #flowers > 0 and rng:NextNumber() < DECOR.FlowerChance then
		local color = flowers[rng:NextInteger(1, #flowers)]
		SceneryParts.Ball("Flower", 0.6, color, SceneryContext.World(context, x, baseY + tall, z + 0.2), model)
	end
	table.insert(items, { x = x, baseY = baseY, model = model })
end

function SceneryDecor.Build(context: SceneryContext.Context, terrainHeights: Terrain.Heights)
	heights = terrainHeights
	local folder = SceneryParts.Folder("Decor", context.root)
	buildBack(context, SceneryParts.Folder("Back", folder))
	if context.theme.cap then
		return
	end
	local front = SceneryParts.Folder("Front", folder)
	local flowers = context.theme.flowers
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
