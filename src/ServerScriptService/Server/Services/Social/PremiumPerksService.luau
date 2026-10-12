--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.Core.GameConfig)

-- Roblox Premium members get a little more Medals (Roblox also pays the game for their playtime). The membership is
-- mirrored to the `PremiumMember` attribute for the client, and follows a subscription made mid-session.
local ATTRIBUTE = "PremiumMember"

local PremiumPerksService = {}

local function isPremium(player: Player): boolean
	return player.MembershipType == Enum.MembershipType.Premium
end

local function publish(player: Player)
	player:SetAttribute(ATTRIBUTE, isPremium(player))
end

function PremiumPerksService:GetMultiplier(player: Player): number
	return if isPremium(player) then GameConfig.Payouts.PremiumMultiplier else 1
end

function PremiumPerksService:Init() end

function PremiumPerksService:Start()
	Players.PlayerAdded:Connect(publish)
	for _, player in Players:GetPlayers() do
		publish(player)
	end
	Players.PlayerMembershipChanged:Connect(publish)
end

return PremiumPerksService
