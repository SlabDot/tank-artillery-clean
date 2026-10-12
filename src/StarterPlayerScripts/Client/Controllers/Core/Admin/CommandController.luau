--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)

local AdminCommandPacket = Packet("AdminCommand", Packet.Any)

local CommandController = {}

function CommandController:Init() end

function CommandController:Start()
	-- Player.Chatted doesn't fire server-side under TextChatService; the server re-checks admin rights.
	TextChatService.SendingMessage:Connect(function(message)
		local text = message and message.Text
		if type(text) == "string" and text:sub(1, 1) == "/" then
			pcall(function() AdminCommandPacket:Fire({ text = text }) end)
		end
	end)
end

return CommandController
