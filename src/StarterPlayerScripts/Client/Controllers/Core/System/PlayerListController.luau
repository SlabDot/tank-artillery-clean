--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")

local ServerRole = require(ReplicatedStorage.Shared.Util.Match.ServerRole)

local IN_MATCH_ATTRIBUTE = "InMatch"
-- TopbarPlus turns the player list back on when a right-side icon closes, so it is set again now and then.
local RECHECK_SECONDS = 1

-- Roblox's player list (the leaderstats board) belongs to the lobby; in a match it would cover the battlefield.
local PlayerListController = {}

local player = Players.LocalPlayer

local function wanted(): boolean
	return not ServerRole.IsMatchServer() and player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true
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
	while true do
		apply()
		task.wait(RECHECK_SECONDS)
	end
end

return PlayerListController
