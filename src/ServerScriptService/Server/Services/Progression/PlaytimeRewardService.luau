--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local QuestConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/QuestConfig")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local PlaytimeRewardUpdate = Packet("PlaytimeRewardUpdate")
local ClaimPlaytimeReward = Packet("ClaimPlaytimeReward")
local RequestPlaytimeData = Packet("RequestPlaytimeData")
local Notify = Packet("Notify")

local CLAIM_GAP = 0.5
local INDEX_PATH = "PlaytimeRewards.CurrentRewardIndex"
local SESSION_PATH = "PlaytimeRewards.TimePlayedThisSession"
local RESUME_SECONDS = 300
local SAVE_EVERY_SECONDS = 30

local PlaytimeRewardService = {}

local log = Log.new("PlaytimeRewardService")
local joinedAt: { [Player]: number } = {}
local readyTokens: { [Player]: number } = {}
local lastClaim: { [Player]: number } = {}

local function elapsed(player: Player): number
	local started = joinedAt[player]
	return if started then math.floor(os.clock() - started) else 0
end

local function currentIndex(player: Player): number
	local index = Loader.DataManager:GetValue(player, INDEX_PATH)
	return if type(index) == "number" then index else 1
end

local function giftSeconds(gift: RewardsConfig.Gift): number
	return gift.minutes * 60
end

function PlaytimeRewardService:GetStatus(player: Player): { [string]: any }
	local index = currentIndex(player)
	local gift = RewardsConfig.Playtime[index]
	local played = elapsed(player)
	return {
		index = index,
		count = #RewardsConfig.Playtime,
		elapsed = played,
		readyAt = if gift then giftSeconds(gift) else 0,
		secondsLeft = if gift then math.max(0, giftSeconds(gift) - played) else 0,
		canClaim = gift ~= nil and played >= giftSeconds(gift),
		text = if gift then gift.text else "",
		completed = gift == nil,
	}
end

function PlaytimeRewardService:SendUpdate(player: Player)
	if joinedAt[player] and PlayerProfile.IsLoaded(player) then
		PlaytimeRewardUpdate:FireClient(player, self:GetStatus(player))
	end
end

-- One pending wake-up per player, re-armed after each claim, instead of a per-second push.
function PlaytimeRewardService:_armReadyNotice(player: Player)
	local token = (readyTokens[player] or 0) + 1
	readyTokens[player] = token
	local status = self:GetStatus(player)
	if status.completed or status.canClaim then
		return
	end
	task.delay(status.secondsLeft, function()
		if readyTokens[player] ~= token or not player.Parent then
			return
		end
		self:SendUpdate(player)
		Notify:FireClient(player, { text = `Gift ready: {status.text}!`, kind = "success" })
	end)
end

local function payGift(player: Player, index: number, gift: RewardsConfig.Gift): boolean
	-- Advanced before paying, so a gift whose claim could not be saved is never paid again and again.
	if not Loader.DataManager:SetValue(player, INDEX_PATH, index + 1) then
		log:Warn("saving the playtime gift %d claim failed; nothing paid", index)
		return false
	end
	local paid = Loader.InventoryService:Grant(player, gift.grants, "Playtime")
	if not paid or #paid < #gift.grants then
		log:Error(
			"playtime gift %d paid %s of %d grants; the rest is lost",
			index,
			tostring(paid and #paid),
			#gift.grants
		)
	end
	log:Info("%s claimed gift %d", player.Name, index)
	return true
end

-- Gifts open in order (only the next one is saved), so a press on a later earned gift opens it together with every
-- earned gift before it; without `upTo` only the next one opens.
function PlaytimeRewardService:ClaimReward(player: Player, upTo: number?): boolean
	if not joinedAt[player] or not PlayerProfile.IsLoaded(player) then
		return false
	end
	local index = currentIndex(player)
	local last = upTo or index
	local target = RewardsConfig.Playtime[last]
	if last < index or not target or elapsed(player) < giftSeconds(target) then
		self:SendUpdate(player)
		return false
	end
	local claimed = false
	for gift = index, last do
		if not payGift(player, gift, RewardsConfig.Playtime[gift]) then
			break
		end
		claimed = true
	end
	self:SendUpdate(player)
	self:_armReadyNotice(player)
	return claimed
end

-- The gift list runs for the day (the daily quests' UTC day), not per server: a match is a teleport to a match server
-- and back, and leaving and rejoining keeps the gifts claimed and the time played, so neither costs progress and a
-- rejoin can't restart the list. Time offline doesn't count; a trip back within RESUME_SECONDS does, and also carries
-- the list over midnight.
function PlaytimeRewardService:_beginSession(player: Player)
	local data = Loader.DataManager
	local leftAt = tonumber(data:GetValue(player, "LastTimeLeaved")) or 0
	local saved = tonumber(data:GetValue(player, SESSION_PATH)) or 0
	local now = os.time()
	local away = now - leftAt
	local trip = away >= 0 and away <= RESUME_SECONDS
	local sameDay = leftAt // QuestConfig.DaySeconds == now // QuestConfig.DaySeconds
	if leftAt > 0 and (sameDay or trip) then
		joinedAt[player] = os.clock() - saved - (if trip then away else 0)
	else
		joinedAt[player] = os.clock()
		data:SetValue(player, INDEX_PATH, 1)
		data:SetValue(player, SESSION_PATH, 0)
	end
	self:SendUpdate(player)
	self:_armReadyNotice(player)
end

function PlaytimeRewardService:Init() end

function PlaytimeRewardService:Start()
	for index, gift in RewardsConfig.Playtime do
		for _, grant in gift.grants do
			if grant.kind == "Item" and not (grant.id and CrateConfig.Items[grant.id]) then
				log:Error("playtime gift %d grants unknown item %s", index, tostring(grant.id))
			end
		end
	end
	PacketGuard.connect(RequestPlaytimeData, "RequestPlaytimeData", 1, function(player)
		self:SendUpdate(player)
	end)
	ClaimPlaytimeReward.OnServerEvent:Connect(function(player: Player, data: any)
		local now = os.clock()
		if now - (lastClaim[player] or 0) < CLAIM_GAP then
			return
		end
		lastClaim[player] = now
		local upTo = if type(data) == "table" then data.upTo else nil
		if upTo ~= nil and (type(upTo) ~= "number" or upTo % 1 ~= 0) then
			return
		end
		self:ClaimReward(player, upTo)
	end)
	PlayerProfile.OnLoaded(function(player)
		self:_beginSession(player)
	end)
	Loader.DataManager.Releasing:Connect(function(player: Player)
		if joinedAt[player] then
			Loader.DataManager:SetValue(player, SESSION_PATH, elapsed(player))
		end
	end)
	-- Saved as it goes, not only on leaving: the leave handler can run after the profile has already been released.
	task.spawn(function()
		while true do
			task.wait(SAVE_EVERY_SECONDS)
			for player in joinedAt do
				if PlayerProfile.IsLoaded(player) then
					Loader.DataManager:SetValue(player, SESSION_PATH, elapsed(player))
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		joinedAt[player] = nil
		readyTokens[player] = nil
		lastClaim[player] = nil
	end)
end

return PlaytimeRewardService
