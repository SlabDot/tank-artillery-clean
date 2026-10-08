--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)

local TankPaint = {}

function TankPaint.SkinIdOf(userId: number): string
	local player = Players:GetPlayerByUserId(userId)
	local id = if player then player:GetAttribute("SkinId") else nil
	return if SkinConfig.Exists(id) then id :: string else SkinConfig.Default
end

return TankPaint
