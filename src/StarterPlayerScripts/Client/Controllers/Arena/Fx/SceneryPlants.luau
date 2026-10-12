--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local SceneryParts = require(script.Parent:WaitForChild("SceneryParts"))

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local NEON = Enum.Material.Neon
local PINE_TIERS = { 6, 4.6, 3.2, 1.8 }
local FACE_CAMERA = CFrame.Angles(0, math.pi / 2, 0)
local CYLINDER: SceneryParts.Look = { shape = Enum.PartType.Cylinder }
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)
local PALM_FRONDS = { 0.35, -0.3, math.pi - 0.35, math.pi + 0.3 }

export type Builder = (model: Model, base: Vector3, scale: number, theme: SceneryConfig.Theme, rng: Random) -> ()

local SceneryPlants = {}

local function at(position: Vector3): CFrame
	return CFrame.new(position)
end

local function pick(list: { Color3 }, rng: Random): Color3
	return list[rng:NextInteger(1, #list)]
end

local function buildTree(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	SceneryParts.Part("Trunk", Vector3.new(1.1, 5, 1.1) * s, theme.trunk, at(base + Vector3.new(0, 2.5 * s, 0)), model)
	local leaf = pick(theme.leaf, rng)
	SceneryParts.Blob("Canopy", Vector3.new(6, 5, 3.4) * s, leaf, at(base + Vector3.new(0, 6.3 * s, 0)), model)
	local crown = SceneryParts.Jitter(leaf, rng, 0.06)
	local crownAt = at(base + Vector3.new(0.6 * s, 8.8 * s, 0.3))
	SceneryParts.Blob("Canopy", Vector3.new(4.4, 3.6, 2.8) * s, crown, crownAt, model)
	local tuftAt = at(base + Vector3.new(-1.6 * s, 7.4 * s, 0.6))
	SceneryParts.Blob("Canopy", Vector3.new(3.2, 2.6, 2.6) * s, leaf:Lerp(WHITE, 0.12), tuftAt, model)
end

local function buildPine(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, _rng: Random)
	SceneryParts.Part("Trunk", Vector3.new(0.9, 3, 0.9) * s, theme.trunk, at(base + Vector3.new(0, 1.5 * s, 0)), model)
	for tier, tierWidth in PINE_TIERS do
		local color = theme.leaf[(tier - 1) % #theme.leaf + 1]
		local position = base + Vector3.new(0, (2.6 + (tier - 1) * 1.8) * s, 0)
		SceneryParts.Part("Tier", Vector3.new(tierWidth, 1.8, 1.8) * s, color, at(position), model)
	end
end

local function buildRock(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	local color = SceneryParts.Jitter(theme.boulder, rng, 0.06)
	local tilt = CFrame.Angles(0, 0, rng:NextNumber(-0.3, 0.3))
	SceneryParts.Blob("Boulder", Vector3.new(3, 2, 2.4) * s, color, at(base + Vector3.new(0, 0.7 * s, 0)) * tilt, model)
	local pebbleAt = at(base + Vector3.new(2 * s, 0.3 * s, 0.4))
	SceneryParts.Blob("Pebble", Vector3.new(1.5, 1.1, 1.4) * s, SceneryParts.Jitter(color, rng, 0.04), pebbleAt, model)
end

local function buildPalm(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	local lean = rng:NextNumber(-0.25, 0.25)
	local lower = at(base + Vector3.new(2 * lean, 2.5, 0) * s) * CFrame.Angles(0, 0, -lean)
	SceneryParts.Part("Trunk", Vector3.new(1, 5.2, 1) * s, theme.trunk, lower, model)
	local upper = at(base + Vector3.new(9.1 * lean, 7.5, 0) * s) * CFrame.Angles(0, 0, -lean * 1.8)
	SceneryParts.Part("Trunk", Vector3.new(0.8, 5, 0.8) * s, theme.trunk:Lerp(WHITE, 0.1), upper, model)
	local topAt = base + Vector3.new(13.5 * lean, 9.8, 0) * s
	for index, angle in PALM_FRONDS do
		local direction = Vector3.new(math.cos(angle), math.sin(angle), index * 0.1 / s)
		local frame = at(topAt + direction * 2.6 * s) * CFrame.Angles(0, 0, angle)
		SceneryParts.Blob("Frond", Vector3.new(6, 1.1, 1.4) * s, pick(theme.leaf, rng), frame, model)
	end
	SceneryParts.Ball("Coconut", 1 * s, theme.trunk:Lerp(BLACK, 0.35), topAt + Vector3.new(0, -0.6 * s, 0.6), model)
end

local function buildPlant(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	local leaf = pick(theme.leaf, rng)
	for index, angle in { 0.25, 0.75, 1.57, 2.39, 2.89 } do
		local length = (if index == 3 then 9 else 7) * s
		local color = if index % 2 == 0 then leaf:Lerp(BLACK, 0.12) else leaf
		local direction = Vector3.new(math.cos(angle), math.sin(angle), 0)
		local frame = at(base + direction * length * 0.45 + Vector3.new(0, 0.3 * s, index * 0.08))
			* CFrame.Angles(0, 0, angle)
		SceneryParts.Blob("Leaf", Vector3.new(length, 2.6 * s, 1.2 * s), color, frame, model)
	end
end

local function buildCoral(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	local color = pick(theme.leaf, rng)
	local tip = color:Lerp(WHITE, 0.3)
	for index, lean in { -0.45, 0.05, 0.5 } do
		local height = (if index == 2 then 5.5 else 3.8) * s
		local foot = base + Vector3.new(lean * 1.6 * s, 0, index * 0.1)
		local frame = at(foot + Vector3.new(lean * height / 2, height / 2, 0)) * CFrame.Angles(0, 0, -lean) * UPRIGHT
		SceneryParts.Part("Branch", Vector3.new(height, 0.9 * s, 0.9 * s), color, frame, model, CYLINDER)
		local top = foot + Vector3.new(lean * height, height * math.cos(lean), 0)
		SceneryParts.Ball("Tip", 1.3 * s, tip, top, model)
	end
end

local function buildLollipop(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	SceneryParts.Part("Stick", Vector3.new(0.6, 7, 0.6) * s, theme.trunk, at(base + Vector3.new(0, 3.5 * s, 0)), model)
	local head = base + Vector3.new(0, 8.4 * s, 0.2)
	local outer = pick(theme.leaf, rng)
	SceneryParts.Part("Candy", Vector3.new(0.6, 5.2, 5.2) * s, outer, at(head) * FACE_CAMERA, model, CYLINDER)
	local ring = at(head + Vector3.new(0, 0, 0.35)) * FACE_CAMERA
	SceneryParts.Part("Swirl", Vector3.new(0.4, 3.4, 3.4) * s, WHITE, ring, model, CYLINDER)
	local core = at(head + Vector3.new(0, 0, 0.6)) * FACE_CAMERA
	SceneryParts.Part("Swirl", Vector3.new(0.4, 1.8, 1.8) * s, pick(theme.leaf, rng), core, model, CYLINDER)
end

local function buildGumdrop(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	SceneryParts.Part("Trunk", Vector3.new(0.9, 4, 0.9) * s, theme.trunk, at(base + Vector3.new(0, 2 * s, 0)), model)
	for tier, width in { 6, 4.6, 3 } do
		local position = base + Vector3.new(0, (3.8 + tier * 1.7) * s, tier * 0.1)
		SceneryParts.Blob("Drop", Vector3.new(width, 2.6, 2.6) * s, pick(theme.leaf, rng), at(position), model)
	end
end

local function buildCrystal(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	local color = pick(theme.leaf, rng)
	for index, lean in { -0.35, 0, 0.4 } do
		local height = (if index == 2 then 5 else 3.2) * s
		local frame = at(base + Vector3.new(lean * height * 0.6, height * 0.4, index * 0.1))
			* CFrame.Angles(0, 0, -lean + math.pi / 4)
		SceneryParts.Part("Shard", Vector3.new(height * 0.5, height * 0.5, 0.8 * s), color, frame, model, {
			material = NEON,
			transparency = 0.15,
		})
	end
end

local function buildBloom(model: Model, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random)
	local height = rng:NextNumber(5, 8) * s
	local stem = pick(theme.leaf, rng)
	local stemAt = at(base + Vector3.new(0, height / 2, 0))
	SceneryParts.Part("Stem", Vector3.new(0.5 * s, height, 0.5 * s), stem, stemAt, model)
	for _, side in { -1, 1 } do
		local frame = at(base + Vector3.new(side * 1 * s, height * 0.35, 0.1)) * CFrame.Angles(0, 0, side * 0.5)
		SceneryParts.Blob("Leaf", Vector3.new(2.4, 0.9, 0.8) * s, stem, frame, model)
	end
	local flower = if #theme.flowers > 0 then pick(theme.flowers, rng) else theme.glow
	local head = base + Vector3.new(0, height + 0.6 * s, 0.2)
	SceneryParts.Ball("Glow", 2.2 * s, flower, head, model, { material = NEON, transparency = 0.1 })
end

SceneryPlants.Builders = {
	tree = buildTree,
	pine = buildPine,
	rock = buildRock,
	palm = buildPalm,
	plant = buildPlant,
	coral = buildCoral,
	lollipop = buildLollipop,
	gumdrop = buildGumdrop,
	crystal = buildCrystal,
	bloom = buildBloom,
} :: { [string]: Builder }

return SceneryPlants
