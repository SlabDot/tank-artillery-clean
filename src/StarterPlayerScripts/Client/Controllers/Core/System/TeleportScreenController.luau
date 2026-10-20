--!strict
-- Shows the authored `Assets/TeleportScreen` (the loading screen's shut doors and logo) while the player is sent to
-- a match server or back to a lobby, instead of Roblox's default teleport screen. The arriving server's loading
-- screen opens on the same doors, so the trip reads as one screen.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")

local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local SCREEN_NAME = "TeleportScreen"
local TO_MATCH_TEXT = "JOINING YOUR MATCH..."
local TO_LOBBY_TEXT = "BACK TO THE LOBBY..."

local TeleportScreenController = {}

local log = Log.new("TeleportScreenController")

function TeleportScreenController:Init() end

function TeleportScreenController:Start()
	local assets = ReplicatedStorage:WaitForChild("Assets", 30)
	local template = assets and assets:WaitForChild(SCREEN_NAME, 30)
	if not template or not template:IsA("ScreenGui") then
		log:WarnOnce(
			SCREEN_NAME,
			"ReplicatedStorage.Assets.%s is missing or not a ScreenGui; the default teleport screen shows instead",
			SCREEN_NAME
		)
		return
	end
	-- The Workspace attribute saying this is a match server can replicate a moment after the controllers start.
	task.wait(1)
	local screen = template:Clone()
	local label = screen:FindFirstChild("Loading", true)
	if label and label:IsA("TextLabel") then
		label.Text = if ServerRole.IsMatchServer() then TO_LOBBY_TEXT else TO_MATCH_TEXT
	end
	pcall(function()
		TeleportService:SetTeleportGui(screen)
	end)
end

return TeleportScreenController
