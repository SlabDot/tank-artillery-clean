--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local CraftingConfig = require(ReplicatedStorage.Shared.Config.CraftingConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local RoomGraph = require(ReplicatedStorage.Shared.Config.RoomGraph)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)

local MaterialSnapshot = Packet("MaterialSnapshot")
local RequestMaterials = Packet("RequestMaterials")
local CollectMaterial = Packet("CollectMaterial")

local SPAWN_TAG = "JoeMaterialSpawn"
local ASSET_FOLDER = "Materials"
local OUTSIDE_ROOM = "Outside"
-- Stand-ins until ReplicatedStorage.Assets.Materials has real models, coloured so rarity reads.
local PLACEHOLDER_SIZE = 0.8
local PLACEHOLDER_COLORS: { [string]: Color3 } = {
	Common = Color3.fromRGB(200, 200, 200),
	Uncommon = Color3.fromRGB(90, 200, 110),
	Rare = Color3.fromRGB(80, 140, 255),
	Secret = Color3.fromRGB(200, 90, 255),
}
-- Slack on the configured reach, so a player at the very edge is not rejected over one frame
-- of movement between their click and the server reading their position.
local REACH_SLACK = 4

type Node = {
	uid: string,
	materialId: string,
	part: BasePart,
	concealed: boolean,
	model: Model?,
}

local MaterialService = {}

local log = Log.new("MaterialService")
local nodes: { [string]: Node } = {}
local warnedModel: { [string]: boolean } = {}

-- A node is "deep" when its room has no door to the outside; Rare and Secret materials are
-- forced into those rooms so the good loot is never in the first room.
local function isDeepRoom(roomId: string?): boolean
	if not roomId then
		return false
	end
	local hops = RoomGraph.Hops(OUTSIDE_ROOM, roomId, true)
	return hops ~= nil and hops > 1
end

local function roomIdOf(part: BasePart): string?
	return Loader.HouseService:RoomAt(part.Position)
end

-- The basement has no room bounds, but everything down the hatch is as deep as the house goes.
local function isDeep(part: BasePart): boolean
	return part.Position.Y < RoundConfig.Basement.DepthY or isDeepRoom(roomIdOf(part))
end

local function assetFor(materialId: string): Model?
	local material = CraftingConfig.GetMaterial(materialId)
	if not material then
		return nil
	end

	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild(ASSET_FOLDER)
	local template = folder and folder:FindFirstChild(material.Model)
	if template and template:IsA("Model") then
		return template
	end

	if not warnedModel[material.Model] then
		warnedModel[material.Model] = true
		log:Warn("no model '%s' in ReplicatedStorage.Assets.%s; '%s' spawns as a placeholder cube",
			material.Model, ASSET_FOLDER, materialId)
	end
	return nil
end

local function placeholder(materialId: string): Model
	local material = CraftingConfig.GetMaterial(materialId)
	local model = Instance.new("Model")
	model.Name = materialId
	local cube = Instance.new("Part")
	cube.Name = "Placeholder"
	cube.Size = Vector3.new(PLACEHOLDER_SIZE, PLACEHOLDER_SIZE, PLACEHOLDER_SIZE)
	cube.Anchored = true
	cube.CanCollide = false
	cube.CanTouch = false
	cube.Material = Enum.Material.SmoothPlastic
	cube.Color = PLACEHOLDER_COLORS[if material then material.Rarity else "Common"] or PLACEHOLDER_COLORS.Common
	cube.Parent = model
	model.PrimaryPart = cube
	return model
end

local function snapshot(): { [string]: any }
	local list = {}
	for uid, node in nodes do
		table.insert(list, {
			uid = uid,
			materialId = node.materialId,
			concealed = node.concealed,
			pos = node.part.Position,
		})
	end
	return { nodes = list }
end

local function broadcast()
	MaterialSnapshot:Fire(snapshot())
end

local function clearNodes()
	for _, node in nodes do
		if node.model then
			node.model:Destroy()
		end
	end
	table.clear(nodes)
end

local function placeNode(part: BasePart, materialId: string)
	local uid = part:GetAttribute("SpawnId")
	if type(uid) ~= "string" then
		log:Warn("%s is missing required attribute SpawnId", part:GetFullName())
		return
	end
	if nodes[uid] then
		log:Warn("duplicate MaterialSpawn SpawnId '%s' at %s", uid, part:GetFullName())
		return
	end

	local concealed = part:GetAttribute("Concealed") == true
	local node: Node = { uid = uid, materialId = materialId, part = part, concealed = concealed, model = nil }

	local template = assetFor(materialId)
	local model = if template then template:Clone() else placeholder(materialId)
	model:PivotTo(part.CFrame)
	model.Parent = Maps.Materials()
	node.model = model

	nodes[uid] = node
end

-- Nodes grouped by their authored Rarity, each group shuffled by SpawnWeight so a heavier
-- node is more likely to be among the ones that actually get filled.
local function weightedNodesByRarity(): { [string]: { BasePart } }
	local byRarity: { [string]: { BasePart } } = {}

	for _, part in Maps.TaggedParts(SPAWN_TAG) do
		local rarity = part:GetAttribute("Rarity")
		if type(rarity) ~= "string" or not CraftingConfig.Spawning.RarityWeights[rarity] then
			log:Warn("%s has Rarity='%s', expected one of Common, Uncommon, Rare, Secret",
				part:GetFullName(), tostring(rarity))
			continue
		end

		local group = byRarity[rarity]
		if not group then
			group = {}
			byRarity[rarity] = group
		end
		table.insert(group, part)
	end

	for rarity, group in byRarity do
		local deepOnly = table.find(CraftingConfig.Spawning.DeepRoomOnly, rarity) ~= nil
		table.sort(group, function(a, b)
			local aw = a:GetAttribute("SpawnWeight")
			local bw = b:GetAttribute("SpawnWeight")
			local aScore = (if type(aw) == "number" then aw else 1) * math.random()
			local bScore = (if type(bw) == "number" then bw else 1) * math.random()
			if deepOnly then
				aScore += if isDeep(a) then 100 else 0
				bScore += if isDeep(b) then 100 else 0
			end
			return aScore > bScore
		end)
	end

	return byRarity
end

function MaterialService:Populate()
	clearNodes()

	local byRarity = weightedNodesByRarity()
	local budget = CraftingConfig.Spawning.TotalNodes
	local filled = 0

	for rarity, guaranteed in CraftingConfig.Spawning.Guaranteed do
		local group = byRarity[rarity]
		local ids = CraftingConfig.MaterialsOfRarity(rarity :: any)
		if not group or #ids == 0 then
			log:Warn("no %s spawn points in the house", rarity)
			continue
		end

		local want = math.min(guaranteed, #group, budget - filled)
		for index = 1, want do
			placeNode(group[index], ids[math.random(#ids)])
			filled += 1
		end
		if want < guaranteed then
			log:Warn("wanted %d %s nodes but the house only offers %d", guaranteed, rarity, #group)
		end
	end

	broadcast()
	log:Info("populated %d material nodes", filled)
end

function MaterialService:GetNode(uid: string): Node?
	return nodes[uid]
end

function MaterialService:Init() end

function MaterialService:Start()
	PacketGuard.connect(RequestMaterials, "RequestMaterials", 1, function(player)
		MaterialSnapshot:FireClient(player, snapshot())
	end)

	-- An action endpoint, so it validates rather than leaning on the rate limiter: a dropped
	-- pickup would silently lose the player's input.
	CollectMaterial.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.uid) ~= "string" then
			return
		end

		local RoundService = Loader.RoundService
		if not RoundService or not RoundService:IsInRound(player) then
			return
		end

		local node = nodes[data.uid]
		if not node then
			return
		end

		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			return
		end
		if (root.Position - node.part.Position).Magnitude > GameConfig.Interaction.Reach + REACH_SLACK then
			log:Debug("%s reached for '%s' from out of range", player.Name, node.uid)
			return
		end

		local InventoryService = Loader.InventoryService
		if InventoryService:AddMaterial(player, node.materialId, 1) <= 0 then
			return
		end

		nodes[node.uid] = nil
		if node.model then
			node.model:Destroy()
		end
		broadcast()

		local material = CraftingConfig.Materials[node.materialId]
		local profile = JoeConfig.Hearing[material.Noise]
		if profile then
			GameEvents.NoiseEmitted:Fire(player, material.Noise :: any, node.part.Position, profile.loudness)
		end
		GameEvents.MaterialCollected:Fire(player, node.materialId, material.Rarity :: any)
	end)

	GameEvents.RoundStarted:Connect(function()
		self:Populate()
	end)

	GameEvents.RoundEnded:Connect(function()
		clearNodes()
		broadcast()
	end)

	Players.PlayerAdded:Connect(function(player)
		MaterialSnapshot:FireClient(player, snapshot())
	end)
end

return MaterialService
