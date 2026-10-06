--!strict
local Players = game:GetService("Players")

local LocalPlayer = Players.LocalPlayer

local ScreenOrientationController = {}

function ScreenOrientationController:Init() end

function ScreenOrientationController:Start()
	local pg = LocalPlayer:WaitForChild("PlayerGui", 30)
	if not pg or not pg:IsA("PlayerGui") then return end
	-- LandscapeSensor still auto-rotates between both landscape sides; the property is inert on PC.
	pg.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
end

return ScreenOrientationController
