--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local Players = game:GetService("Players")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Log = require(ReplicatedStorage.Shared.Util.Log)

local log = Log.new("PlaytimeRewardService")

local PlaytimeRewardUpdatePacket = Packet("PlaytimeRewardUpdate", Packet.Any)
local ClaimPlaytimeRewardPacket = Packet("ClaimPlaytimeReward", Packet.Any)
local RequestPlaytimeDataPacket = Packet("RequestPlaytimeData", Packet.Any)
local NotifyPacket = Packet("Notify", Packet.Any)

local CURRENCY_ICON = "rbxassetid://112267953921011"

-- Placeholder amounts until the M4 economy pass moves these into Shared/Config.
local REWARDS = {
	[1] = { Time = 5 * 60,  Currency = 100, Icon = CURRENCY_ICON },
	[2] = { Time = 10 * 60, Currency = 200, Icon = CURRENCY_ICON },
	[3] = { Time = 20 * 60, Currency = 400, Icon = CURRENCY_ICON },
	[4] = { Time = 30 * 60, Currency = 800, Icon = CURRENCY_ICON },
}

local function abbrevCash(n: number): string
	if n >= 1e12 then return string.format("+%.1fT", n / 1e12):gsub("%.0T", "T") end
	if n >= 1e9 then return (string.format("+%.1fB", n / 1e9):gsub("%.0B", "B")) end
	if n >= 1e6 then return (string.format("+%.1fM", n / 1e6):gsub("%.0M", "M")) end
	if n >= 1e3 then return (string.format("+%.0fK", n / 1e3)) end
	return "+" .. tostring(math.floor(n))
end

local PlaytimeRewardService = {}

local DataManager
local CurrencyService

local playerTimers: { [Player]: number } = {}

local function rewardCash(reward: any): number
	return (reward and tonumber(reward.Currency)) or 0
end

local function rewardDescription(amount: number): string
	local s = tostring(math.floor(amount))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return formatted .. " Scrap"
end

local function getIndex(player: Player): number
	local idx = DataManager and DataManager:GetValue(player, "PlaytimeRewards.CurrentRewardIndex")
	if type(idx) ~= "number" then idx = 1 end
	return idx
end

local function buildPayload(player: Player)
	local idx = getIndex(player)
	local elapsed = playerTimers[player] or 0
	local reward = REWARDS[idx]
	local completed = idx > #REWARDS
	local total = reward and reward.Time or 0
	local cash = rewardCash(reward)

	return {
		RewardIndex = idx,
		ElapsedTime = elapsed,
		TotalTime = total,
		TimeToNext = (reward and math.max(0, reward.Time - elapsed)) or 0,
		CanClaim = (reward ~= nil) and elapsed >= total,
		Icon = reward and reward.Icon or "",
		AmountText = (cash > 0) and abbrevCash(cash) or "",
		Description = (cash > 0) and rewardDescription(cash) or "",
		Completed = completed,
	}
end

function PlaytimeRewardService:SendUpdate(player: Player)
	if not player or not player.Parent then return end
	if not DataManager then return end
	PlaytimeRewardUpdatePacket:FireClient(player, buildPayload(player))
end

function PlaytimeRewardService:ClaimReward(player: Player): boolean
	if not player or not player.Parent then return false end
	if not player:GetAttribute("DataLoaded") then return false end

	local idx = getIndex(player)
	local reward = REWARDS[idx]
	if not reward then return false end

	local elapsed = playerTimers[player] or 0
	if elapsed < reward.Time then
		return false
	end

	local amount = rewardCash(reward)
	if amount > 0 then
		CurrencyService:Grant(player, "Currency", amount, "Playtime")
		do
			local Analytics = Loader.AnalyticsService
			if Analytics then
				pcall(function() Analytics:LogCurrencySource(player, amount, "Playtime") end)
			end
		end
	end

	DataManager:SetValue(player, "PlaytimeRewards.CurrentRewardIndex", idx + 1)

	NotifyPacket:FireClient(player, {
		text = "Playtime reward! " .. rewardDescription(amount),
		kind = "reward",
	})

	self:SendUpdate(player)
	log:Info("%s claimed reward %d", player.Name, idx)
	return true
end

function PlaytimeRewardService:GetRewards()
	return REWARDS
end

function PlaytimeRewardService:Init()
	DataManager = Loader.DataManager
	CurrencyService = Loader.CurrencyService
end

local function waitForData(player: Player): boolean
	local t = 0
	while player.Parent and not player:GetAttribute("DataLoaded") and t < 30 do
		task.wait(0.1)
		t += 0.1
	end
	return player.Parent ~= nil and player:GetAttribute("DataLoaded") == true
end

function PlaytimeRewardService:_beginTracking(player: Player)
	if not waitForData(player) then return end

	DataManager:SetValue(player, "PlaytimeRewards.TimePlayedThisSession", 0)
	if type(DataManager:GetValue(player, "PlaytimeRewards.CurrentRewardIndex")) ~= "number" then
		DataManager:SetValue(player, "PlaytimeRewards.CurrentRewardIndex", 1)
	end
	playerTimers[player] = 0

	task.wait(1) -- let the client controller wire up
	self:SendUpdate(player)

	while player.Parent do
		task.wait(1)
		playerTimers[player] = (playerTimers[player] or 0) + 1
		local elapsed = playerTimers[player]

		if elapsed % 10 == 0 then
			DataManager:SetValue(player, "PlaytimeRewards.TimePlayedThisSession", elapsed)
			DataManager:AdjustValue(player, "Playtime", 10)
		end

		-- Once all rewards are claimed we still tick Playtime but stop pushing.
		if getIndex(player) > #REWARDS then continue end

		self:SendUpdate(player)
	end
end

function PlaytimeRewardService:Start()
	-- Each packet spawns a thread that can wait 30s for DataLoaded, so spam would pile up threads.
	PacketGuard.connect(RequestPlaytimeDataPacket, "RequestPlaytimeData", 5, function(player)
		task.spawn(function()
			if waitForData(player) then
				self:SendUpdate(player)
			end
		end)
	end)

	ClaimPlaytimeRewardPacket.OnServerEvent:Connect(function(player)
		self:ClaimReward(player)
	end)

	Players.PlayerAdded:Connect(function(player)
		task.spawn(function()
			self:_beginTracking(player)
		end)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(function()
			self:_beginTracking(player)
		end)
	end

	Players.PlayerRemoving:Connect(function(player)
		if playerTimers[player] and DataManager then
			DataManager:SetValue(player, "PlaytimeRewards.TimePlayedThisSession", playerTimers[player])
		end
		playerTimers[player] = nil
	end)
end

return PlaytimeRewardService
