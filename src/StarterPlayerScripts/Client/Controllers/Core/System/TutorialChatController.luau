--!strict
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

-- Set (to 1) while the player is in their first match, and the lobby guide's step while it runs.
local FIRST_MATCH_ATTRIBUTE = "FirstMatchRound"
local LOBBY_GUIDE_ATTRIBUTE = "LobbyGuide"
-- The core scripts may still be starting at join, when setting a core GUI fails; it is set again now and then.
local RECHECK_SECONDS = 1

-- Roblox's chat sits over the tutorial's hints and opens when a new player hovers it, so it waits until the tutorial
-- (the first match, then the lobby guide's steps) is done.
local TutorialChatController = {}

local player = Players.LocalPlayer

local function wanted(): boolean
	return player:GetAttribute(FIRST_MATCH_ATTRIBUTE) == nil and player:GetAttribute(LOBBY_GUIDE_ATTRIBUTE) == nil
end

local function apply()
	local shown = wanted()
	pcall(function()
		if StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Chat) ~= shown then
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, shown)
		end
	end)
end

function TutorialChatController:Init() end

function TutorialChatController:Start()
	-- Consoles keep chat hidden for good (ConsoleController), so nothing here may turn it back on.
	if GuiService:IsTenFootInterface() then
		return
	end
	player:GetAttributeChangedSignal(FIRST_MATCH_ATTRIBUTE):Connect(apply)
	player:GetAttributeChangedSignal(LOBBY_GUIDE_ATTRIBUTE):Connect(apply)
	while true do
		apply()
		task.wait(RECHECK_SECONDS)
	end
end

return TutorialChatController
