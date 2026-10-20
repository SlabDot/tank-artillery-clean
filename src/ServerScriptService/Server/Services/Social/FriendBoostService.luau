--!strict

local Players = game:GetService("Players")

local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PartyConfig = require("@game/ReplicatedStorage/Shared/Config/Core/PartyConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local FriendBoostUpdate = Packet("FriendBoostUpdate")
local RequestFriendBoostData = Packet("RequestFriendBoostData")

local FriendBoostService = {}

local log = Log.new("FriendBoostService")
-- Friendship is symmetric and checking it is a web call, so each pair is asked once, when the second of them joins.
local friendsOf: { [Player]: { [Player]: boolean } } = {}

local function countOf(player: Player): number
	local count = 0
	local mine = friendsOf[player]
	if not mine then
		return 0
	end
	for other in mine do
		if other.Parent then
			count += 1
		end
	end
	return count
end

local function pushTo(player: Player)
	if not player or not player.Parent then return end
	pcall(function()
		FriendBoostUpdate:FireClient(player, { FriendCount = countOf(player) })
	end)
end

local function addPlayer(player: Player)
	local mine = friendsOf[player] or {}
	friendsOf[player] = mine
	for _, other in Players:GetPlayers() do
		if other == player or mine[other] then
			continue
		end
		local ok, isFriend = pcall(function()
			return player:IsFriendsWithAsync(other.UserId)
		end)
		if not ok then
			log:Warn("IsFriendsWithAsync for the friend boost failed: %s; that pair gets no boost", tostring(isFriend))
		end
		if ok and isFriend and player.Parent and other.Parent and friendsOf[other] then
			mine[other] = true
			friendsOf[other][player] = true
			pushTo(other)
		end
	end
	pushTo(player)
end

local function removePlayer(player: Player)
	local mine = friendsOf[player]
	friendsOf[player] = nil
	if not mine then
		return
	end
	for other in mine do
		local theirs = friendsOf[other]
		if theirs then
			theirs[player] = nil
			pushTo(other)
		end
	end
end

function FriendBoostService:GetFriendCount(player: Player): number
	return countOf(player)
end

function FriendBoostService:GetMultiplier(player: Player): number
	return 1 + countOf(player) * PartyConfig.FriendBoostPerFriend
end

function FriendBoostService:Init()
end

function FriendBoostService:Start()
	-- The count is kept up to date on every join and leave, so a request only re-sends it.
	PacketGuard.connect(RequestFriendBoostData, "RequestFriendBoostData", 10, pushTo)

	Players.PlayerAdded:Connect(function(player)
		friendsOf[player] = friendsOf[player] or {}
		task.spawn(addPlayer, player)
	end)
	Players.PlayerRemoving:Connect(removePlayer)
	for _, player in Players:GetPlayers() do
		friendsOf[player] = friendsOf[player] or {}
	end
	for _, player in Players:GetPlayers() do
		task.spawn(addPlayer, player)
	end
end

return FriendBoostService
