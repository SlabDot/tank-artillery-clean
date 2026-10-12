--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClientReady = require(ReplicatedStorage.Shared.Util.Core.ClientReady)
local ServerRole = require(ReplicatedStorage.Shared.Util.Match.ServerRole)
local LobbyPanels = require(script.Parent.Parent:WaitForChild("LobbyPanels"))
local UiFocus = require(script.Parent.Parent.Parent:WaitForChild("Core"):WaitForChild("Ui"):WaitForChild("UiFocus"))
local ArenaContext = require(script.Parent.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("ArenaContext"))

local PANEL_NAME = "LevelRewards"
local GUIDE_ATTRIBUTE = "LobbyGuide"
local IN_MATCH_ATTRIBUTE = "InMatch"
-- The lobby HUD slides in and other popups (a streak save, crates opening) get their turn first.
local SETTLE_SECONDS = 2.5
local POLL_SECONDS = 0.5
-- Gives up on a lobby that never comes clear, rather than opening the road in the middle of something later.
local GIVE_UP_SECONDS = 90

-- Rewards wait on the Level Rewards road instead of popping up mid-match: back in the lobby after a round (or on
-- arriving from a match server), the road opens by itself when there is something to claim, so the player sees
-- the claim, the VIP row and the Tank Club offer.
local LevelRoadPromptController = {}

local player = Players.LocalPlayer
local token = 0

-- InMatch clears as the result screen opens, while the win or loss scene still plays: the road waits until the
-- arena is gone and the doors have opened back onto the lobby.
local function clear(): boolean
	local doors = Loader.TransitionController
	return player:GetAttribute(GUIDE_ATTRIBUTE) == nil
		and player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true
		and not ArenaContext.inArena
		and (doors == nil or doors:IsOpen())
		and LobbyPanels.Current() == nil
		and not UiFocus.IsFocused()
end

local function hasClaimable(): boolean
	local rewards = Loader.LevelRewardsController
	return rewards ~= nil and rewards:HasClaimable()
end

local function prompt()
	token += 1
	local mine = token
	task.wait(SETTLE_SECONDS)
	local giveUp = os.clock() + GIVE_UP_SECONDS
	while mine == token and os.clock() < giveUp do
		if clear() then
			if hasClaimable() then
				LobbyPanels.Open(PANEL_NAME)
			end
			return
		end
		task.wait(POLL_SECONDS)
	end
end

function LevelRoadPromptController:Init() end

function LevelRoadPromptController:Start()
	if ServerRole.IsMatchServer() then
		return
	end
	task.spawn(function()
		ClientReady.WaitForDataLoaded()
		ClientReady.WaitForLoadingDone()
		prompt()
	end)
	-- A round played on this server: the player comes back out of it here.
	player:GetAttributeChangedSignal(IN_MATCH_ATTRIBUTE):Connect(function()
		if player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true then
			task.spawn(prompt)
		end
	end)
end

return LevelRoadPromptController
