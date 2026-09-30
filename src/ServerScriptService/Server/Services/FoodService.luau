--!strict
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local CraftingConfig = require(ReplicatedStorage.Shared.Config.CraftingConfig)
local Enums = require(ReplicatedStorage.Shared.Config.Enums)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)

local PROMPT_NAME = "FoodPrompt"
local SPAWN_TAG = "JoeFoodSpawn"
local ASSET_FOLDER = "Food"
local SPAWNED_FOLDER = "Food"
-- Slack on the prompt's own distance for the server's reach check, so a player at the very
-- edge is not rejected over a frame of movement between the trigger and the position read.
local REACH_SLACK = 4

type Pickup = {
	itemId: string,
	model: Model,
	part: BasePart,
	parent: Instance,
	prompt: ProximityPrompt,
	spawned: boolean,
}

local FoodService = {}

local log = Log.new("FoodService")
local pickups: { [ProximityPrompt]: Pickup } = {}
local taken: { Pickup } = {}
local spawnedModels: { Model } = {}
local warnedAsset: { [string]: boolean } = {}

local function shuffle<T>(list: { T })
	for index = #list, 2, -1 do
		local swap = math.random(index)
		list[index], list[swap] = list[swap], list[index]
	end
end

local function foodIds(): { [string]: boolean }
	local ids: { [string]: boolean } = {}
	for id, recipe in CraftingConfig.Recipes do
		if recipe.Found and recipe.Use == Enums.ItemUse.Eat then
			ids[id] = true
		end
	end
	return ids
end

local function searchRoot(): Instance
	return Maps.Interior() or Maps.House() or Workspace
end

-- A food prop is a Model named after a food id. The nested check keeps a container model from
-- being counted as well as the food inside it.
local function findFoodModels(): { { itemId: string, model: Model } }
	local ids = foodIds()
	local found: { { itemId: string, model: Model } } = {}
	if not next(ids) then
		return found
	end

	local claimed: { [Instance]: boolean } = {}
	for _, descendant in searchRoot():GetDescendants() do
		if not descendant:IsA("Model") or not ids[descendant.Name] then
			continue
		end

		local nested = false
		local ancestor = descendant.Parent
		while ancestor and ancestor ~= Workspace do
			if claimed[ancestor] then
				nested = true
				break
			end
			ancestor = ancestor.Parent
		end
		if nested then
			continue
		end

		claimed[descendant] = true
		table.insert(found, { itemId = descendant.Name, model = descendant })
	end
	return found
end

local function anchorPart(model: Model): BasePart?
	if model.PrimaryPart then
		return model.PrimaryPart
	end
	return model:FindFirstChildWhichIsA("BasePart", true)
end

local function clearPickups()
	for _, pickup in pickups do
		pickup.prompt:Destroy()
	end
	table.clear(pickups)

	for _, pickup in taken do
		pickup.model.Parent = pickup.parent
	end
	table.clear(taken)

	for _, model in spawnedModels do
		model:Destroy()
	end
	table.clear(spawnedModels)
end

local function arm(itemId: string, model: Model, spawned: boolean): boolean
	local part = anchorPart(model)
	if not part then
		return false
	end

	local recipe = CraftingConfig.GetRecipe(itemId)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = PROMPT_NAME
	prompt.ActionText = "Take"
	prompt.ObjectText = if recipe then recipe.Name else itemId
	prompt.HoldDuration = GameConfig.Hunger.Food.PickupHoldSeconds
	prompt.MaxActivationDistance = GameConfig.Hunger.Food.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = part

	pickups[prompt] = {
		itemId = itemId,
		model = model,
		part = part,
		parent = model.Parent :: Instance,
		prompt = prompt,
		spawned = spawned,
	}
	return true
end

local function spawnedFolder(): Folder
	local props = Maps.MatchProps()
	local existing = props:FindFirstChild(SPAWNED_FOLDER)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = SPAWNED_FOLDER
	folder.Parent = props
	return folder
end

local function assetFor(itemId: string): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild(ASSET_FOLDER)
	local template = folder and folder:FindFirstChild(itemId)
	if template and template:IsA("Model") then
		return template
	end
	if not warnedAsset[itemId] then
		warnedAsset[itemId] = true
		log:Warn("no model '%s' in ReplicatedStorage.Assets.%s", itemId, ASSET_FOLDER)
	end
	return nil
end

local function rollMeal(): string?
	local total = 0
	for itemId, weight in GameConfig.Hunger.Food.SpawnWeights do
		if CraftingConfig.GetRecipe(itemId) then
			total += weight
		end
	end
	if total <= 0 then
		return nil
	end

	local roll = math.random() * total
	for itemId, weight in GameConfig.Hunger.Food.SpawnWeights do
		if not CraftingConfig.GetRecipe(itemId) then
			continue
		end
		roll -= weight
		if roll <= 0 then
			return itemId
		end
	end
	return nil
end

local function spawnMeals(): number
	local points = Maps.TaggedParts(SPAWN_TAG)
	if #points == 0 then
		log:Warn("no %s points in the map; no meals spawn this round", SPAWN_TAG)
		return 0
	end
	shuffle(points)

	local folder = spawnedFolder()
	local spawned = 0
	for index = 1, math.min(GameConfig.Hunger.Food.SpawnCount, #points) do
		local itemId = rollMeal()
		local template = itemId and assetFor(itemId)
		if not itemId or not template then
			continue
		end

		local point = points[index]
		local surface = point.CFrame * CFrame.new(0, -point.Size.Y / 2, 0)
		local model = template:Clone()
		model:PivotTo(surface * CFrame.Angles(0, math.random() * math.pi * 2, 0))
		model.Parent = folder
		table.insert(spawnedModels, model)

		if arm(itemId, model, true) then
			spawned += 1
		end
	end
	return spawned
end

function FoodService:Populate()
	clearPickups()

	local candidates = findFoodModels()
	local spawned = spawnMeals()
	if #candidates == 0 then
		log:Warn("no food props under %s; only spawned meals this round", searchRoot():GetFullName())
		return
	end
	shuffle(candidates)

	local armed = 0
	local budget = GameConfig.Hunger.Food.MaxPickups
	for _, candidate in candidates do
		if armed >= budget then
			break
		end
		if arm(candidate.itemId, candidate.model, false) then
			armed += 1
		end
	end

	log:Info("armed %d of %d food props and spawned %d meals", armed, #candidates, spawned)
end

function FoodService:Take(player: Player, prompt: ProximityPrompt): boolean
	local pickup = pickups[prompt]
	if not pickup then
		return false
	end

	local RoundService = Loader.RoundService
	if not RoundService or not RoundService:IsInRound(player) then
		return false
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	if (root.Position - pickup.part.Position).Magnitude > GameConfig.Hunger.Food.PromptDistance + REACH_SLACK then
		log:Debug("%s reached for '%s' from out of range", player.Name, pickup.itemId)
		return false
	end

	local recipe = CraftingConfig.GetRecipe(pickup.itemId)
	if not recipe then
		return false
	end

	local InventoryService = Loader.InventoryService
	if not InventoryService:AddItem(player, pickup.itemId, recipe.Charges) then
		return false
	end

	pickups[prompt] = nil
	prompt:Destroy()
	if pickup.spawned then
		pickup.model:Destroy()
	else
		-- An authored prop is parked rather than destroyed and put back when the round ends.
		pickup.model.Parent = nil
		table.insert(taken, pickup)
	end

	local profile = JoeConfig.Hearing[Enums.NoiseKind.Drop]
	if profile then
		GameEvents.NoiseEmitted:Fire(player, Enums.NoiseKind.Drop :: any, pickup.part.Position, profile.loudness)
	end
	return true
end

function FoodService:Init() end

function FoodService:Start()
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		if prompt.Name ~= PROMPT_NAME then
			return
		end
		self:Take(player, prompt)
	end)

	GameEvents.RoundStarted:Connect(function()
		self:Populate()
	end)

	GameEvents.RoundEnded:Connect(function()
		clearPickups()
	end)
end

return FoodService
