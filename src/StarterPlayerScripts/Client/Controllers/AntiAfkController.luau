--!strict
local Players          = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TeleportService  = game:GetService("TeleportService")
local RunService       = game:GetService("RunService")

local AntiAfkController = {}

local AFK_TIMEOUT = 18 * 60
local CHECK_INTERVAL = 10

local player = Players.LocalPlayer
local lastInput = os.clock()

local function bump()
	lastInput = os.clock()
end

function AntiAfkController:Init() end

function AntiAfkController:Start()
	-- The rejoin dodges Roblox's 20-minute AFK kick, but in Studio it would yank the dev out mid-test.
	if RunService:IsStudio() then return end

	UserInputService.InputBegan:Connect(bump)
	UserInputService.InputChanged:Connect(bump)
	UserInputService.TouchTap:Connect(bump)

	task.spawn(function()
		while true do
			task.wait(CHECK_INTERVAL)
			if os.clock() - lastInput >= AFK_TIMEOUT then
				pcall(function()
					TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, player)
				end)
				bump()
			end
		end
	end)
end

return AntiAfkController
