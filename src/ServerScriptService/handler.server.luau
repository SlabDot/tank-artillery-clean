--!strict
--!optimize 2

-- // Roblox Services

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

-- // Imports

local General: GeneralModule = require(ServerStorage.Modules.General)
local WorldInteractions = require(ServerStorage.Modules.WorldInteractions)
local Television = require(ServerStorage.Modules.Television)
local Awareness = require(ServerStorage.Modules.JoeAI.Awareness)
local ControllerRegistry = require(ServerStorage.Modules.JoeAI.ControllerRegistry)
local JoeConfig = require(ServerStorage.Modules.JoeAI.Config)
local JoeReplication = require(ServerStorage.Modules.JoeAI.Replication)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)

local Notify = Packet("Notify")

-- // Types

type GeneralModule = {
	DoorSetHolder: (doorModel: Model, holderKey: any, shouldHold: boolean, fromPosition: Vector3?) -> (),
	IsHolding: (doorModel: Model, holderKey: any) -> boolean,
	ThrowTool: (player: Player, tool: any, aimDirection: any, distance: any) -> BasePart?,
}

-- // Constants

local DOOR_INTERACTION_RANGE = 15
local DOOR_REQUEST_INTERVAL = 0.15
local THROW_REQUEST_INTERVAL = 0.2
-- Rattling a locked handle is quieter than opening the door, but Joe can still hear it.
local LOCKED_RATTLE_FRACTION = 0.5

-- // Variables

local mainRemote = ReplicatedStorage:WaitForChild("main") :: RemoteEvent
local doors = Workspace.House.Doors
local lastRequest: {[Player]: {[string]: number}} = {}

-- // Local Methods

local function consumeRequest(player: Player, key: string, interval: number): boolean
	local now = os.clock()
	local playerRequests = lastRequest[player]
	if not playerRequests then
		playerRequests = {}
		lastRequest[player] = playerRequests
	end
	local previous = playerRequests[key] or -math.huge
	if now - previous < interval then
		return false
	end
	playerRequests[key] = now
	return true
end

-- // Main

WorldInteractions.Start(mainRemote)
Television.Start()

Workspace.ChildRemoved:Connect(function(child)
	if child:IsA("Model") then
		ControllerRegistry.Destroy(child)
	end
end)

mainRemote.OnServerEvent:Connect(function(player, action, arg1, arg2, arg3)
	if type(action) ~= "string" then
		return
	end
	if action == "joe/ready" then
		JoeReplication.MarkReady(player)
	elseif action == "door/toggle" or action == "open_door" then
		if not consumeRequest(player, "door", DOOR_REQUEST_INTERVAL) then
			return
		end
		if typeof(arg1) ~= "Instance" or not arg1:IsA("Model") or not arg1:IsDescendantOf(doors) then
			return
		end

		local clickPart = arg1:FindFirstChild("open_click")
		local character = player.Character
		local rootPart = character and character:FindFirstChild("HumanoidRootPart")
		if not clickPart or not clickPart:IsA("BasePart") or not rootPart or not rootPart:IsA("BasePart") then
			return
		end
		if (rootPart.Position - clickPart.Position).Magnitude > DOOR_INTERACTION_RANGE then
			return
		end

		local currentlyHolding = General.IsHolding(arg1, player)
		if not currentlyHolding and arg1:GetAttribute("Locked") == true then
			Notify:FireClient(player, { text = Loader.DoorService:LockedHint(arg1), kind = "error" })
			Awareness.ReportNoise(player, clickPart.Position, JoeConfig.DoorNoiseStrength * LOCKED_RATTLE_FRACTION)
			return
		end
		General.DoorSetHolder(arg1, player, not currentlyHolding, rootPart.Position)
		Awareness.ReportNoise(player, clickPart.Position, JoeConfig.DoorNoiseStrength)
	elseif action == "world/drop" then
		WorldInteractions.Release(player, arg1, arg2, 0, true)
	elseif action == "throw/release" or action == "throw_tool" then
		if not consumeRequest(player, "throw", THROW_REQUEST_INTERVAL) then
			return
		end
		if WorldInteractions.OwnsTool(player, arg1) then
			WorldInteractions.Release(player, arg1, arg2, arg3, false)
			return
		end
		local thrownPart = General.ThrowTool(player, arg1, arg2, arg3)
		if thrownPart then
			Awareness.TrackImpact(player, thrownPart, JoeConfig.ThrowNoiseStrength)
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	lastRequest[player] = nil
end)

for _, door in doors:GetChildren() do
	for _, instance in door:GetDescendants() do
		if instance:IsA("BasePart") then
			pcall(function()
				instance:SetNetworkOwner(nil)
			end)
		end
	end
end

