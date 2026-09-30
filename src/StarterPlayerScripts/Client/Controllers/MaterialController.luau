--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local CraftingConfig = require(ReplicatedStorage.Shared.Config.CraftingConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local PullRetry = require(ReplicatedStorage.Shared.Util.PullRetry)

local MaterialSnapshot = Packet("MaterialSnapshot")
local RequestMaterials = Packet("RequestMaterials")
local CollectMaterial = Packet("CollectMaterial")

local MaterialController = {}

local anchors = Janitor.new()
local shown: { [string]: boolean } = {}
local folder: Folder? = nil
local answered = false

local function anchorFolder(): Folder
	local existing = folder
	if existing and existing.Parent then
		return existing
	end
	local created = Instance.new("Folder")
	created.Name = "MaterialPrompts"
	created.Parent = Workspace
	folder = created
	return created
end

local function addNode(uid: string, materialId: string, position: Vector3)
	local material = CraftingConfig.GetMaterial(materialId)
	local anchor = Instance.new("Part")
	anchor.Name = uid
	anchor.Size = Vector3.new(1, 1, 1)
	anchor.Position = position
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Pick up"
	prompt.ObjectText = if material then material.Name else materialId
	prompt.HoldDuration = GameConfig.Interaction.PickupHoldSeconds
	prompt.MaxActivationDistance = GameConfig.Interaction.Reach
	prompt.RequiresLineOfSight = false
	prompt.Parent = anchor
	prompt.Triggered:Connect(function()
		CollectMaterial:Fire({ uid = uid })
	end)

	anchor.Parent = anchorFolder()
	anchors:Add(anchor, "Destroy", uid)
	shown[uid] = true
end

local function render(data: { [string]: any })
	local list = data.nodes
	if type(list) ~= "table" then
		return
	end

	local present: { [string]: boolean } = {}
	for _, node in list do
		if type(node) ~= "table" or type(node.uid) ~= "string" or type(node.materialId) ~= "string" then
			continue
		end
		if typeof(node.pos) ~= "Vector3" then
			continue
		end
		present[node.uid] = true
		if not shown[node.uid] then
			addNode(node.uid, node.materialId, node.pos)
		end
	end

	for uid in shown do
		if not present[uid] then
			anchors:Remove(uid)
			shown[uid] = nil
		end
	end
end

function MaterialController:Init() end

function MaterialController:Start()
	MaterialSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		answered = true
		render(data)
	end)

	PullRetry.Run(RequestMaterials, function()
		return answered
	end, "RequestMaterials")
end

return MaterialController
