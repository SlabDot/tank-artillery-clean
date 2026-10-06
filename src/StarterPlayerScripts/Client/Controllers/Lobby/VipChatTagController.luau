--!strict
local Players         = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")

local VipChatTagController = {}

local VIP_TAG_ATTR = "VipPerksActive"
local TAG_PREFIX   = "<font color='#FFC82D'>[★ VIP ★]</font> "

function VipChatTagController:Init() end

function VipChatTagController:Start()
	-- OnIncomingMessage is write-only, so a prior callback cannot be chained; the pcall keeps chat alive.
	TextChatService.OnIncomingMessage = function(message: TextChatMessage)
		local props = Instance.new("TextChatMessageProperties")
		local ok = pcall(function()
			local textSource = message.TextSource
			if not textSource then return end
			local plr = Players:GetPlayerByUserId(textSource.UserId)
			if plr and plr:GetAttribute(VIP_TAG_ATTR) == true then
				props.PrefixText = TAG_PREFIX .. (message.PrefixText or "")
			end
		end)
		if not ok then return nil end
		return props
	end
end

return VipChatTagController
