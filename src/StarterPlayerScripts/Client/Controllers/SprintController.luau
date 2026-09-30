--!strict
-- Sends sprint intent. It never touches WalkSpeed: SprintService decides whether the sprint is
-- allowed and how fast the character actually moves. The cost is hunger, billed by HungerService.
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)

local SprintIntent = Packet("SprintIntent")

local ACTION_NAME = "JoeSprint"

local SprintController = {}

local held = false

local function send(sprinting: boolean)
	if sprinting == held then
		return
	end
	held = sprinting
	SprintIntent:Fire({ sprinting = sprinting })
end

function SprintController:IsHeld(): boolean
	return held
end

-- Touch has no shift key, so the same action toggles there instead of tracking a hold.
local function isToggle(): boolean
	return GameConfig.Mobile.SprintIsToggle and UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function onAction(_: string, state: Enum.UserInputState): Enum.ContextActionResult?
	if state == Enum.UserInputState.Begin then
		send(if isToggle() then not held else true)
	elseif state ~= Enum.UserInputState.Change and not isToggle() then
		send(false)
	end
	return Enum.ContextActionResult.Pass
end

function SprintController:Init() end

function SprintController:Start()
	-- CreateTouchButton gives phones the button the keyboard gets for free.
	ContextActionService:BindAction(ACTION_NAME, onAction, true, Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift)
	ContextActionService:SetTitle(ACTION_NAME, "Sprint")

	local player = Players.LocalPlayer

	-- A character that dies mid-sprint never releases the key, so the intent is dropped here as
	-- well as on the server.
	local function watch(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			humanoid.Died:Connect(function()
				send(false)
			end)
		end
	end

	if player.Character then
		watch(player.Character)
	end
	player.CharacterAdded:Connect(function(character)
		held = false
		watch(character)
	end)

	UserInputService.WindowFocusReleased:Connect(function()
		send(false)
	end)
end

return SprintController
