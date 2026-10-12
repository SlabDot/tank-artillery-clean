--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PacketGuard = require(ServerScriptService.Modules.Core.PacketGuard)
local PlayerProfile = require(ServerScriptService.Modules.Core.PlayerProfile)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.Progression.RewardsConfig)
local SubscriptionConfig = require(ReplicatedStorage.Shared.Config.Economy.SubscriptionConfig)
local Log = require(ReplicatedStorage.Shared.Util.Core.Log)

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
	DataManager:SetValue(player, "DailyRewards.Streak", status.streak + 1)
	DataManager:SetValue(player, "DailyRewards.LastClaimed", os.time())
	Loader.InventoryService:Grant(player, reward.grants, "Daily")
	local Club = Loader.SubscriptionService
	if Club and Club:IsMember(player) then
		Loader.InventoryService:AddMedals(player, SubscriptionConfig.DailyMedals, "ClubDaily")
	end
	GameEvents.DailyRewardClaimed:Fire(player, status.day)

	Notify:FireClient(player, { text = `Day {status.day} reward: {reward.text}!`, kind = "success" })
	log:Info("%s claimed daily day %d (streak %d)", player.Name, status.day, status.streak + 1)
	self:SendUpdate(player)
	return true
end

function DailyRewardService:Init() end

function DailyRewardService:Start()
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
