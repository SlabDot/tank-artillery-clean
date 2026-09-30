--!strict
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Log = require(ReplicatedStorage.Shared.Util.Log)

local HideEnter = Packet("HideEnter")
local HideExit = Packet("HideExit")
local HidePeek = Packet("HidePeek")
local HideState = Packet("HideState")
local RequestHideState = Packet("RequestHideState")

local SPOT_TAG = "JoeHidingSpot"
local PROMPT_DISTANCE = 10
local LEAVE_KEY = Enum.KeyCode.E
local PEEK_KEY = Enum.KeyCode.Q

local HidingController = {}

local log = Log.new("HidingController")
local player = Players.LocalPlayer

local prompts = Janitor.new()
local spotId: string? = nil
local peekAllowed = false
local cameraPoint: BasePart? = nil

local function spotById(id: string): Model?
	for _, model in CollectionService:GetTagged(SPOT_TAG) do
		if model:IsA("Model") and model:GetAttribute("SpotId") == id then
			return model
		end
	end
	return nil
end

-- Inside a spot the camera sits on the authored CameraPoint; peeking leans it out to where the
-- player climbed in, which is the whole trade — you see the room, the room sees you.
local function applyCamera(peeking: boolean)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	if not spotId then
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		camera.CameraType = Enum.CameraType.Custom
		if humanoid and humanoid:IsA("Humanoid") then
			camera.CameraSubject = humanoid
		end
		return
	end

	local model = spotById(spotId)
	local point = if peeking then model and model:FindFirstChild("EnterPoint") else cameraPoint
	point = point or cameraPoint
	if point and point:IsA("BasePart") then
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = point.CFrame
	end
end

local function promptFor(model: Model)
	local id = model:GetAttribute("SpotId")
	local enter = model:FindFirstChild("EnterPoint")
	if type(id) ~= "string" or not (enter and enter:IsA("BasePart")) then
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Hide"
	prompt.ObjectText = tostring(model:GetAttribute("SpotKind") or "Hiding Spot")
	prompt.MaxActivationDistance = PROMPT_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Parent = enter

	-- Indexed by SpotId: the house is rebuilt every round, and re-indexing drops the prompt that
	-- went with the old one instead of stacking a fresh one beside it.
	prompts:Add(prompt, "Destroy", id)
	prompts:Add(prompt.Triggered:Connect(function()
		if not spotId then
			HideEnter:Fire({ uid = id })
		end
	end), "Disconnect", id .. ":trigger")
end

function HidingController:IsHidden(): boolean
	return spotId ~= nil
end

function HidingController:Leave()
	if spotId then
		HideExit:Fire({})
	end
end

function HidingController:Init() end

function HidingController:Start()
	for _, model in CollectionService:GetTagged(SPOT_TAG) do
		if model:IsA("Model") then
			promptFor(model)
		end
	end
	prompts:Add(CollectionService:GetInstanceAddedSignal(SPOT_TAG):Connect(function(model)
		if model:IsA("Model") then
			promptFor(model)
		end
	end), "Disconnect")

	-- The server owns whether the player is hidden; this only reflects it.
	HideState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end

		spotId = if type(data.uid) == "string" then data.uid else nil
		peekAllowed = data.peekAllowed == true

		cameraPoint = nil
		if spotId then
			local model = spotById(spotId)
			local point = model and model:FindFirstChild("CameraPoint")
			cameraPoint = if point and point:IsA("BasePart") then point else nil
			if not cameraPoint then
				log:Warn("hiding spot '%s' has no CameraPoint; the camera stays where it was", spotId)
			end
		end
		applyCamera(data.peeking == true)
	end)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or not spotId then
			return
		end
		if input.KeyCode == LEAVE_KEY then
			self:Leave()
		elseif input.KeyCode == PEEK_KEY and peekAllowed then
			HidePeek:Fire({ peeking = true })
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == PEEK_KEY and spotId then
			HidePeek:Fire({ peeking = false })
		end
	end)

	RequestHideState:Fire({})
end

return HidingController
