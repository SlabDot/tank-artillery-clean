--!strict
--!optimize 2

-- // Roblox Services

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

-- // Imports

local Config = require(ReplicatedStorage.SharedModules.InteractionConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Awareness = require(script.Parent.JoeAI.Awareness)

-- // Constants

local SCREEN_TAG = "JoeTelevision"

-- // Variables

local log = Log.new("Television")
local started = false
local lastToggle = -math.huge

-- // Main

local Television = {}

-- // Public Methods

-- The screen is found by tag, not by path, so the TV can be moved between rooms in Studio
-- without breaking the prompt or Joe's TV routine.
function Television.GetScreen(): BasePart?
	for _, instance in CollectionService:GetTagged(SCREEN_TAG) do
		if instance:IsA("BasePart") and instance:IsDescendantOf(Workspace) then
			return instance
		end
	end
	return nil
end

function Television.SetEnabled(screen: BasePart, enabled: boolean)
	screen:SetAttribute("InteractionPowered", enabled)
	local prompt = screen:FindFirstChild("TelevisionPower")
	if prompt and prompt:IsA("ProximityPrompt") then
		prompt.ActionText = enabled and "Turn off" or "Turn on"
	end
end

function Television.Start()
	if started then
		return
	end
	started = true
	local screen = Television.GetScreen()
	if not screen then
		log:Warn("no BasePart tagged %s in Workspace; the TV prompt and Joe's TV routine are off", SCREEN_TAG)
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TelevisionPower"
	prompt.ObjectText = "Television"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.MaxActivationDistance = Config.InteractionRange
	prompt.RequiresLineOfSight = true
	prompt.Parent = screen
	Television.SetEnabled(screen, false)
	local television = screen.Parent or screen
	prompt.Triggered:Connect(function(player)
		local now = os.clock()
		if now - lastToggle < Config.TelevisionInterval or player.Parent ~= Players then
			return
		end
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if
			not character
			or not character:IsDescendantOf(Workspace)
			or not head
			or not head:IsA("BasePart")
			or not humanoid
			or humanoid.Health <= 0
			or not (head.Position.Magnitude < math.huge)
			or (humanoid.RootPart ~= nil and humanoid.RootPart.Anchored)
			or (head.Position - screen.Position).Magnitude > Config.InteractionRange
		then
			return
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { character }
		params.RespectCanCollide = true
		local hit = Workspace:Raycast(head.Position, screen.Position - head.Position, params)
		if hit and not hit.Instance:IsDescendantOf(television) then
			return
		end
		lastToggle = now
		Television.SetEnabled(screen, screen:GetAttribute("InteractionPowered") ~= true)
		Awareness.ReportNoise(player, screen.Position, 0.85)
	end)
end

return Television
