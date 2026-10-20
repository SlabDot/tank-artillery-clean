--!strict
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local LobbyPanels = require("../../Lobby/LobbyPanels")
local ArenaContext = require("../../Arena/View/ArenaContext")
local UiFocus = require("../Ui/UiFocus")

local IN_MATCH_ATTRIBUTE = "InMatch"
local LOBBY_GUIDE_ATTRIBUTE = "LobbyGuide"
-- TopbarPlus turns the player list back on when a right-side icon closes, so it is set again now and then.
local RECHECK_SECONDS = 0.5

-- Roblox's player list (the leaderstats board) belongs to the open lobby: in a match it would cover the battlefield,
-- and over a panel, a reveal or the lobby guide it cannot be closed on some devices and sits on what they show.
local PlayerListController = {}

local player = Players.LocalPlayer

local function wanted(): boolean
	-- InMatch clears as the result screen opens, which still stands in the arena: the list waits until it is left.
	return not ServerRole.IsMatchServer()
		and player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true
		and not ArenaContext.inArena
		and player:GetAttribute(LOBBY_GUIDE_ATTRIBUTE) == nil
		and LobbyPanels.Current() == nil
		and not UiFocus.IsFocused()
end

local function apply()
	local shown = wanted()
	-- Fails while the core scripts are still starting; the next check tries again.
	pcall(function()
		if StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.PlayerList) ~= shown then
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, shown)
		end
	end)
end

function PlayerListController:Init() end

function PlayerListController:Start()
	player:GetAttributeChangedSignal(IN_MATCH_ATTRIBUTE):Connect(apply)
	player:GetAttributeChangedSignal(LOBBY_GUIDE_ATTRIBUTE):Connect(apply)
	LobbyPanels.Changed:Connect(apply)
	while true do
		apply()
		task.wait(RECHECK_SECONDS)
	end
end

return PlayerListController
