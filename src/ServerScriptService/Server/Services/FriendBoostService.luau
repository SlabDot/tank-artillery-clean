--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local PacketGuard = require(ServerScriptService.Modules.PacketGuard)

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)

local FriendBoostUpdate = Packet("FriendBoostUpdate")
local RequestFriendBoostData = Packet("RequestFriendBoostData")

local BOOST_PER_FRIEND = 0.05

local FriendBoostService = {}

local friendCounts: { [Player]: number } = {}

local function pushTo(player: Player)
	if not player or not player.Parent then return end
	pcall(function()
		FriendBoostUpdate:FireClient(player, { FriendCount = friendCounts[player] or 0 })
	end)
end

function FriendBoostService:RecalculateAll()
	local players = Players:GetPlayers()
	for _, player in ipairs(players) do
		local count = 0
		for _, other in ipairs(players) do
			if other ~= player then
				local ok, isFriend = pcall(function()
					return player:IsFriendsWith(other.UserId)
				end)
				if ok and isFriend then
					count += 1
				end
			end
		end
		friendCounts[player] = count
		pushTo(player)
	end
end

function FriendBoostService:GetFriendCount(player: Player): number
	return friendCounts[player] or 0
end

function FriendBoostService:GetMultiplier(player: Player): number
	return 1 + (friendCounts[player] or 0) * BOOST_PER_FRIEND
end

function FriendBoostService:Init()
end

function FriendBoostService:Start()
	-- Heavily rate limited: each request is an O(players²) sweep of IsFriendsWith web calls, and
	-- spamming it would trip the friends-API throttle and zero every player's boost.
	PacketGuard.connect(RequestFriendBoostData, "RequestFriendBoostData", 10, function(player)
		task.spawn(function()
			local t = 0
			while player.Parent and not player:GetAttribute("DataLoaded") and t < 30 do
				task.wait(0.1)
				t += 0.1
			end
			if not player.Parent then return end
			self:RecalculateAll()
		end)
	end)

	Players.PlayerAdded:Connect(function()
		task.defer(function()
			self:RecalculateAll()
		end)
	end)

	Players.PlayerRemoving:Connect(function(player)
		friendCounts[player] = nil
		task.defer(function()
			self:RecalculateAll()
		end)
	end)

	self:RecalculateAll()
end

return FriendBoostService
