--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local LevelUnlocks = require("@game/ReplicatedStorage/Shared/Util/Data/LevelUnlocks")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local LobbyPanels = require("../LobbyPanels")
local UiFocus = require("../../Core/Ui/UiFocus")
local ArenaContext = require("../../Arena/View/ArenaContext")
local LobbyPace = require("../LobbyPace")

local PANEL_NAME = "LevelRewards"
local MOMENT = "LevelUp"
local GUIDE_ATTRIBUTE = "LobbyGuide"
local IN_MATCH_ATTRIBUTE = "InMatch"
local LEVEL_UP_SOUND = "Reveal_Chime"
-- The lobby HUD slides in and other popups (a streak save, crates opening) get their turn first.
local SETTLE_SECONDS = 2.5
local POLL_SECONDS = 0.5
-- Gives up on a lobby that never comes clear, rather than opening the road in the middle of something later.
local GIVE_UP_SECONDS = 90
local REVEAL_START_SECONDS = 1
local REVEAL_GIVE_UP = 60

-- Back in the lobby (after a round, on arriving from a match server, or levelling up right there) the player is told
-- about their level, when the lobby's pace gives it a turn (LobbyPace): a new level shows what it unlocked in the
-- reveal, and rewards waiting on the road get a toast with a CLAIM button. The road itself never opens by itself.
local LevelRoadPromptController = {}

local player = Players.LocalPlayer
local token = 0
-- The level the lobby last celebrated (nil until the player's XP arrives: a join never celebrates old levels).
local seenLevel: number? = nil

-- InMatch clears as the result screen opens, while the win or loss scene still plays: this waits until the arena is
-- gone and the doors have opened back onto the lobby.
local function clear(): boolean
	local doors = Loader.TransitionController
	return player:GetAttribute(GUIDE_ATTRIBUTE) == nil
		and player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true
		and not ArenaContext.inArena
		and (doors == nil or doors:IsOpen())
		and LobbyPanels.Current() == nil
		and not UiFocus.IsFocused()
end

local function waitFor(check: () -> boolean, timeout: number): boolean
	local giveUp = os.clock() + timeout
	while not check() and os.clock() < giveUp do
		task.wait(POLL_SECONDS)
	end
	return check()
end

-- Shows what levels after `from` up to `to` unlocked to play with; the crates and Medals wait on the road.
local function celebrate(from: number, to: number)
	local playable = {}
	for _, unlock in LevelUnlocks.Between(from, to) do
		if LevelUnlocks.IsPlayable(unlock) then
			table.insert(playable, unlock)
		end
	end
	local reveal = Loader.RewardRevealController
	if #playable == 0 or not reveal then
		Sfx.Play(LEVEL_UP_SOUND)
		return
	end
	reveal:ShowLevelUp(to, playable)
	waitFor(UiFocus.IsFocused, REVEAL_START_SECONDS)
	waitFor(function()
		return not UiFocus.IsFocused()
	end, REVEAL_GIVE_UP)
end

local function remind(count: number)
	local notifications = Loader.NotificationController
	if not notifications then
		return
	end
	local text = if count == 1 then "1 LEVEL REWARD WAITING!" else `{count} LEVEL REWARDS WAITING!`
	notifications:ShowAction(text, "success", "CLAIM", function()
		LobbyPanels.Open(PANEL_NAME)
	end)
end

-- Whether there is a level-up or a waiting reward to tell about; nil until the player's level is known.
local function news(): boolean?
	local rewards = Loader.LevelRewardsController
	local level = rewards and rewards:Level()
	if not rewards or not level then
		return nil
	end
	seenLevel = seenLevel or level
	return level > (seenLevel :: number) or rewards:HasClaimable()
end

local function tell()
	local rewards = Loader.LevelRewardsController
	local level = rewards and rewards:Level()
	if not rewards or not level then
		return
	end
	local from = seenLevel or level
	seenLevel = level
	if level > from then
		celebrate(from, level)
	end
	if rewards:HasClaimable() then
		remind(rewards:PendingCount())
	end
end

-- Tells the player about their level once the lobby is clear; a newer call replaces one still waiting.
function LevelRoadPromptController:Prompt()
	token += 1
	local mine = token
	task.spawn(function()
		task.wait(SETTLE_SECONDS)
		local giveUp = os.clock() + GIVE_UP_SECONDS
		while mine == token and os.clock() < giveUp do
			local waiting = news()
			if waiting == false then
				return
			end
			if waiting and clear() and LobbyPace.Ready(MOMENT) then
				LobbyPace.Shown(MOMENT)
				tell()
				return
			end
			task.wait(POLL_SECONDS)
		end
	end)
end

function LevelRoadPromptController:Init() end

function LevelRoadPromptController:Start()
	if ServerRole.IsMatchServer() then
		return
	end
	task.spawn(function()
		ClientReady.WaitForDataLoaded()
		ClientReady.WaitForLoadingDone()
		self:Prompt()
	end)
	-- A round played on this server: the player comes back out of it here.
	player:GetAttributeChangedSignal(IN_MATCH_ATTRIBUTE):Connect(function()
		if player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true then
			self:Prompt()
		end
	end)
end

return LevelRoadPromptController
