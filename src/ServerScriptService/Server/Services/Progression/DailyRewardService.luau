--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local SubscriptionConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/SubscriptionConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local DailyRewardUpdate = Packet("DailyRewardUpdate")
local ClaimDailyReward = Packet("ClaimDailyReward")
local RequestDailyRewardData = Packet("RequestDailyRewardData")
local Notify = Packet("Notify")

local CLAIM_GAP = 0.5

export type Status = {
	day: number,
	claimed: number,
	canClaim: boolean,
	secondsLeft: number,
	streak: number,
	reset: boolean,
}

local DailyRewardService = {}

local log = Log.new("DailyRewardService")
local lastClaim: { [Player]: number } = {}

local function saved(player: Player): (number, number)
	local profile = PlayerProfile.Get(player)
	local daily = profile and profile.DailyRewards
	if type(daily) ~= "table" then
		return 0, 0
	end
	return math.max(0, tonumber(daily.Streak) or 0), tonumber(daily.LastClaimed) or 0
end

function DailyRewardService:GetStatus(player: Player): Status
	local daily = RewardsConfig.Daily
	local dayCount = #daily.Days
	local streak, lastClaimed = saved(player)
	local now = os.time()
	local since = now - lastClaimed
	local reset = lastClaimed > 0 and since >= daily.StreakResetSeconds
	if reset or lastClaimed <= 0 then
		streak = 0
	end
	local canClaim = lastClaimed <= 0 or since >= daily.ClaimCooldownSeconds
	local day = streak % dayCount + 1
	return {
		day = day,
		claimed = if canClaim or streak == 0 then day - 1 else (streak - 1) % dayCount + 1,
		canClaim = canClaim,
		secondsLeft = if canClaim then 0 else daily.ClaimCooldownSeconds - since,
		streak = streak,
		reset = reset,
	}
end

function DailyRewardService:SendUpdate(player: Player)
	if PlayerProfile.IsLoaded(player) then
		DailyRewardUpdate:FireClient(player, self:GetStatus(player))
	end
end

function DailyRewardService:Claim(player: Player): boolean
	if not PlayerProfile.IsLoaded(player) then
		return false
	end
	local status = self:GetStatus(player)
	local reward = RewardsConfig.Daily.Days[status.day]
	if not status.canClaim or not reward then
		self:SendUpdate(player)
		return false
	end
	local DataManager = Loader.DataManager
	-- Saved before paying, so a claim that could not be recorded is never paid (and so never repeatable).
	if
		not DataManager:SetValue(player, "DailyRewards.Streak", status.streak + 1)
		or not DataManager:SetValue(player, "DailyRewards.LastClaimed", os.time())
	then
		log:Warn("saving the daily reward day %d claim failed; nothing paid", status.day)
		return false
	end
	local paid = Loader.InventoryService:Grant(player, reward.grants, "Daily")
	if not paid or #paid < #reward.grants then
		log:Error(
			"daily reward day %d paid %s of %d grants; the rest is lost",
			status.day,
			tostring(paid and #paid),
			#reward.grants
		)
	end
	local Club = Loader.SubscriptionService
	if Club and Club:IsMember(player) then
		if not Loader.InventoryService:AddMedals(player, SubscriptionConfig.DailyMedals, "ClubDaily") then
			log:Error("paying the Club daily Medals failed; not paid")
		end
	end
	GameEvents.DailyRewardClaimed:Fire(player, status.day)

	Notify:FireClient(player, { text = `Day {status.day} reward: {reward.text}!`, kind = "success" })
	log:Info("%s claimed daily day %d (streak %d)", player.Name, status.day, status.streak + 1)
	self:SendUpdate(player)
	return true
end

function DailyRewardService:Init() end

function DailyRewardService:Start()
	for day, reward in RewardsConfig.Daily.Days do
		for _, grant in reward.grants do
			if grant.kind == "Item" and not (grant.id and CrateConfig.Items[grant.id]) then
				log:Error("daily day %d grants unknown item %s", day, tostring(grant.id))
			end
		end
	end
	PacketGuard.connect(RequestDailyRewardData, "RequestDailyRewardData", 1, function(player)
		self:SendUpdate(player)
	end)
	ClaimDailyReward.OnServerEvent:Connect(function(player: Player)
		local now = os.clock()
		if now - (lastClaim[player] or 0) < CLAIM_GAP then
			return
		end
		lastClaim[player] = now
		self:Claim(player)
	end)
	PlayerProfile.OnLoaded(function(player)
		self:SendUpdate(player)
		if self:GetStatus(player).canClaim then
			Notify:FireClient(player, { text = "Your daily reward is ready in the Shop!", kind = "success" })
			GameEvents.DailyRewardOffered:Fire(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastClaim[player] = nil
	end)
end

return DailyRewardService
