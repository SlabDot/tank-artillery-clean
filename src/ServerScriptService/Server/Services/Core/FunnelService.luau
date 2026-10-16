--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local FunnelConfig = require("@game/ReplicatedStorage/Shared/Config/Core/FunnelConfig")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")

local FunnelStep = Packet("FunnelStep")

local MAX_SESSION_ID = 64
local MATCH = "Match"

type Session = { id: string, last: number }

local FunnelService = {}

local sessions: { [Player]: { [string]: Session } } = {}
local opened = 0

-- Moves `player` along `funnel` to `step`; see FunnelConfig for how attempts open and close.
function FunnelService:Step(player: Player, funnel: string, step: string)
	local def = FunnelConfig.Funnels[funnel]
	local index = if def then table.find(def.steps, step) else nil
	if not def or not index or not player.Parent then
		return
	end
	local mine = sessions[player]
	if not mine then
		mine = {}
		sessions[player] = mine
	end
	local session = mine[funnel]
	if index == 1 and not (session and def.keepOpen) then
		opened += 1
		local fresh: Session = { id = `{player.UserId}-{os.time()}-{opened}`, last = 0 }
		mine[funnel] = fresh
		session = fresh
	end
	if not session or index <= session.last then
		return
	end
	session.last = index
	Loader.AnalyticsService:LogFunnelStep(player, funnel, session.id, index, step)
	if index == #def.steps then
		mine[funnel] = nil
	end
end

-- Teleport data that carries `players`' open match attempts to their match server.
function FunnelService:Carry(players: { Player }): { [string]: any }
	local carried = {}
	for _, player in players do
		local session = sessions[player] and sessions[player][MATCH]
		if session then
			carried[tostring(player.UserId)] = { id = session.id, last = session.last }
		end
	end
	return { funnels = carried }
end

-- Teleport data comes through the client, so the carried attempt is checked before it is taken up.
local function adoptCarried(player: Player)
	local data: any = player:GetJoinData().TeleportData
	local funnels = if type(data) == "table" then data.funnels else nil
	local carried = if type(funnels) == "table" then funnels[tostring(player.UserId)] else nil
	if type(carried) ~= "table" or type(carried.id) ~= "string" or #carried.id > MAX_SESSION_ID then
		return
	end
	if type(carried.last) ~= "number" or carried.last ~= carried.last then
		return
	end
	local steps = #FunnelConfig.Funnels[MATCH].steps
	sessions[player] = { [MATCH] = { id = carried.id, last = math.clamp(math.floor(carried.last), 0, steps) } }
	FunnelService:Step(player, MATCH, "Arrived")
end

local function onClientStep(player: Player, data: any)
	if type(data) ~= "table" or type(data.funnel) ~= "string" or type(data.step) ~= "string" then
		return
	end
	local def = FunnelConfig.Funnels[data.funnel]
	if not def or not def.client or not def.client[data.step] then
		return
	end
	if PacketGuard.allow(player, `FunnelStep:{data.funnel}:{data.step}`, FunnelConfig.ClientGapSeconds) then
		FunnelService:Step(player, data.funnel, data.step)
	end
end

local function connectMatch()
	GameEvents.QueueJoined:Connect(function(player: Player)
		FunnelService:Step(player, MATCH, "QueueJoined")
	end)
	GameEvents.MatchFound:Connect(function(player: Player)
		FunnelService:Step(player, MATCH, "MatchFound")
	end)
	GameEvents.RoundStarted:Connect(function(_matchId: number, players: { Player })
		for _, player in players do
			-- A match server logged Arrived as they joined; a match played right here in the lobby arrives as it starts.
			FunnelService:Step(player, MATCH, "Arrived")
			FunnelService:Step(player, MATCH, "RoundStarted")
		end
	end)
	GameEvents.ShotFired:Connect(function(player: Player)
		FunnelService:Step(player, MATCH, "FirstShot")
	end)
	GameEvents.RoundEnded:Connect(function(matchId: number)
		for _, player in Loader.RoundService:GetPlayers(matchId) do
			FunnelService:Step(player, MATCH, "RoundFinished")
		end
	end)
	GameEvents.PlayAgainPressed:Connect(function(player: Player)
		FunnelService:Step(player, MATCH, "PlayAgain")
	end)
	if ServerRole.IsMatchServer() then
		Players.PlayerAdded:Connect(adoptCarried)
		for _, player in Players:GetPlayers() do
			adoptCarried(player)
		end
	end
end

local function connectRewards()
	GameEvents.CrateOpened:Connect(function(player: Player)
		FunnelService:Step(player, "Crate", "CrateOpened")
	end)
	GameEvents.DailyRewardOffered:Connect(function(player: Player)
		FunnelService:Step(player, "Daily", "Offered")
	end)
	GameEvents.DailyRewardClaimed:Connect(function(player: Player)
		FunnelService:Step(player, "Daily", "Claimed")
	end)
	GameEvents.WeaponUpgraded:Connect(function(player: Player)
		FunnelService:Step(player, "Upgrade", "Upgraded")
	end)
	GameEvents.QuestCompleted:Connect(function(player: Player)
		FunnelService:Step(player, "Quest", "QuestCompleted")
	end)
	GameEvents.QuestClaimed:Connect(function(player: Player)
		FunnelService:Step(player, "Quest", "RewardClaimed")
	end)
end

function FunnelService:Init() end

function FunnelService:Start()
	FunnelStep.OnServerEvent:Connect(onClientStep)
	connectMatch()
	connectRewards()
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
	end)
end

return FunnelService
