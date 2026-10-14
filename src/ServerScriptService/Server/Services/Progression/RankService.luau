--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local ProgressionKit = require("@game/ServerScriptService/Modules/ProgressionKit")
local GameConfig = require("@game/ReplicatedStorage/Shared/Config/Core/GameConfig")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")

local RankSnapshot = Packet("RankSnapshot")
local RequestProgressionData = Packet("RequestProgressionData")
local Notify = Packet("Notify")

local RankService = {}

local function statSource(stat: string, weight: number): (Player) -> number
	return function(player: Player): number
		local data = PlayerProfile.Get(player)
		local stats = data and data.Stats
		local value = if type(stats) == "table" then tonumber(stats[stat]) else nil
		return (value or 0) * weight
	end
end

local sources: { [string]: (Player) -> number } = {}
for stat: string, weight: number in GameConfig.Rank.PointsPerStat :: { [string]: number } do
	sources[stat] = statSource(stat, weight)
end

local ladder = ProgressionKit.Ladder.new({
	name = "Rank",
	thresholds = GameConfig.Rank.Thresholds,
	sources = sources,
	onChanged = function(player: Player, points: number, index: number, previous: number?)
		local service: any = RankService
		Loader.DataManager:SetValue(player, "RankPoints", points)
		service:SendSnapshot(player)
		if previous and index > previous then
			GameEvents.RankChanged:Fire(player, index, previous)
			Notify:FireClient(player, { text = `Rank up! You are now Rank {index}.`, kind = "success" })
		end
	end,
})

function RankService:GetRank(player: Player): number
	return ladder:GetIndex(player)
end

function RankService:SendSnapshot(player: Player)
	local index = ladder:GetIndex(player)
	RankSnapshot:FireClient(player, {
		rank = index,
		points = ladder:GetPoints(player),
		nextPoints = ladder:ThresholdFor(index + 1),
	})
end

function RankService:Init() end

function RankService:Start()
	PacketGuard.connect(RequestProgressionData, "RequestProgressionData", 1, function(player)
		self:SendSnapshot(player)
		Loader.ClassService:SendSnapshot(player)
	end)

	PlayerProfile.OnLoaded(function(player)
		-- A read before the data loaded cached rank 1, which would make this first real rank look like a rank-up.
		ladder:Forget(player)
		ladder:Recompute(player)
		self:SendSnapshot(player)
	end)

	Loader.DataManager.Changed:Connect(function(player: Player, path: string)
		if string.sub(path, 1, 6) == "Stats." then
			ladder:RecomputeSoon(player)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		ladder:Forget(player)
	end)
end

return RankService
