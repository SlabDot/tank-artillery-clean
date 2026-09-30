--!strict
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local CraftingConfig = require(ReplicatedStorage.Shared.Config.CraftingConfig)
local Enums = require(ReplicatedStorage.Shared.Config.Enums)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)

local Notify = Packet("Notify")

local SPAWN_TAG = "JoeItemSpawn"
local PROMPT_NAME = "ItemPrompt"
local ASSET_FOLDER = "Items"
local SPAWNED_FOLDER = "Items"
local REACH_SLACK = 4
-- Stand-in until ReplicatedStorage.Assets.Items has a model for the item.
local PLACEHOLDER_SIZE = Vector3.new(1.4, 0.7, 0.9)
local PLACEHOLDER_COLOR = Color3.fromRGB(230, 170, 60)

type Pickup = {
	itemId: string,
	model: Model,
	part: BasePart,
}

local ItemSpawnService = {}

local log = Log.new("ItemSpawnService")
local pickups: { [ProximityPrompt]: Pickup } = {}
local warnedAsset: { [string]: boolean } = {}

local function shuffle<T>(list: { T })
	for index = #list, 2, -1 do
		local swap = math.random(index)
		list[index], list[swap] = list[swap], list[index]
	end
end

local function rollItem(): string?
	local total = 0
	for itemId, weight in CraftingConfig.ItemSpawning.Weights do
		if CraftingConfig.GetRecipe(itemId) then
			total += weight
		end
	end
	local roll = math.random() * total
	for itemId, weight in CraftingConfig.ItemSpawning.Weights do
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

local function modelFor(itemId: string): Model
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild(ASSET_FOLDER)
	local template = folder and folder:FindFirstChild(itemId)
	if template and template:IsA("Model") then
		return template:Clone()
	end
	if not warnedAsset[itemId] then
		warnedAsset[itemId] = true
		log:Warn("no model '%s' in ReplicatedStorage.Assets.%s; it spawns as a placeholder", itemId, ASSET_FOLDER)
	end
	local model = Instance.new("Model")
	model.Name = itemId
	local box = Instance.new("Part")
	box.Name = "Placeholder"
	box.Size = PLACEHOLDER_SIZE
	box.Color = PLACEHOLDER_COLOR
	box.Material = Enum.Material.SmoothPlastic
	box.Anchored = true
	box.CanCollide = false
	box.Parent = model
	model.PrimaryPart = box
	return model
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

local function clear()
	for prompt, pickup in pickups do
		prompt:Destroy()
		pickup.model:Destroy()
	end
	table.clear(pickups)
end

function ItemSpawnService:Populate()
	clear()
	local points = Maps.TaggedParts(SPAWN_TAG)
	if #points == 0 then
		log:Warn("no %s points in the map; no items spawn this round", SPAWN_TAG)
		return
	end
	shuffle(points)

	local folder = spawnedFolder()
	for index = 1, math.min(CraftingConfig.ItemSpawning.Count, #points) do
		local itemId = rollItem()
		local recipe = itemId and CraftingConfig.GetRecipe(itemId)
		if not itemId or not recipe then
			continue
		end
		local point = points[index]
		local model = modelFor(itemId)
		model:PivotTo(point.CFrame * CFrame.Angles(0, math.random() * math.pi * 2, 0))
		model.Parent = folder
		local part = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
		if not part then
			model:Destroy()
			continue
		end

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = PROMPT_NAME
		prompt.ActionText = "Take"
		prompt.ObjectText = recipe.Name
		prompt.HoldDuration = GameConfig.Interaction.PickupHoldSeconds
		prompt.MaxActivationDistance = GameConfig.Interaction.Reach
		prompt.RequiresLineOfSight = false
		prompt.Parent = part
		pickups[prompt] = { itemId = itemId, model = model, part = part }
	end
	log:Info("placed %d items", #folder:GetChildren())
end

function ItemSpawnService:Take(player: Player, prompt: ProximityPrompt): boolean
	local pickup = pickups[prompt]
	if not pickup or not Loader.RoundService:IsInRound(player) then
		return false
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	if (root.Position - pickup.part.Position).Magnitude > GameConfig.Interaction.Reach + REACH_SLACK then
		return false
	end
	local recipe = CraftingConfig.GetRecipe(pickup.itemId)
	if not recipe then
		return false
	end
	if not Loader.InventoryService:AddItem(player, pickup.itemId, recipe.Charges) then
		Notify:FireClient(player, { text = "Your hands are full.", kind = "error" })
		return false
	end

	pickups[prompt] = nil
	prompt:Destroy()
	pickup.model:Destroy()
	local profile = JoeConfig.Hearing[Enums.NoiseKind.Drop]
	GameEvents.NoiseEmitted:Fire(player, Enums.NoiseKind.Drop :: any, pickup.part.Position, profile.loudness)
	return true
end

function ItemSpawnService:Init() end

function ItemSpawnService:Start()
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		if prompt.Name == PROMPT_NAME then
			self:Take(player, prompt)
		end
	end)
	GameEvents.RoundStarted:Connect(function()
		self:Populate()
	end)
	GameEvents.RoundEnded:Connect(function()
		clear()
	end)
end

return ItemSpawnService
