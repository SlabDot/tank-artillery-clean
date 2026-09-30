--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService     = game:GetService("SocialService")
local Players           = game:GetService("Players")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local UIKit = require(ReplicatedStorage.Shared.Util.UIKit)

local FriendBoostController = {}

local player = Players.LocalPlayer
-- Percent, display only; keep in step with FriendBoostService.BOOST_PER_FRIEND by hand.
local BOOST_PER_FRIEND = 5

local boostLabel: Instance? = nil

local function updateDisplay(friendCount: number)
	if not boostLabel then return end
	UIKit.SetText(boostLabel, ("Friend Boost: +%d%%"):format(friendCount * BOOST_PER_FRIEND))
end

function FriendBoostController:Init() end

function FriendBoostController:Start()
	local playerGui = player:WaitForChild("PlayerGui", 30)
	if not playerGui then return end
	local hud = playerGui:WaitForChild("HUD", 15)
	if not hud then return end

	-- One ImageButton is both the invite prompt and the boost readout.
	local frame = hud:FindFirstChild("FriendBoost")
	local inviteButton = (frame and frame:FindFirstChildWhichIsA("GuiButton"))
		or hud:FindFirstChild("ButtonInvite", true)
	if inviteButton and inviteButton:IsA("GuiButton") then
		inviteButton.Activated:Connect(function()
			-- PromptGameInvite throws on platforms where invites are unavailable.
			pcall(function()
				if SocialService:CanSendGameInviteAsync(player) then
					SocialService:PromptGameInvite(player)
				end
			end)
		end)
	else
		warn("[FriendBoostController] no invite button under HUD.FriendBoost; invite prompt unbound")
	end

	local labelRoot = frame or inviteButton
	boostLabel = labelRoot and (labelRoot:FindFirstChild("Boost", true)
		or labelRoot:FindFirstChildWhichIsA("TextLabel", true))
	updateDisplay(0)

	local ok, updatePacket = pcall(function() return Packet("FriendBoostUpdate") end)
	if ok and updatePacket then
		updatePacket.OnClientEvent:Connect(function(data)
			if type(data) == "table" and data.FriendCount then
				updateDisplay(data.FriendCount)
			end
		end)
		task.defer(function()
			pcall(function()
				local req = Packet("RequestFriendBoostData")
				req:Fire({})
			end)
		end)
	else
		warn("[FriendBoostController] FriendBoostUpdate packet unavailable; boost display idle")
	end
end

return FriendBoostController
