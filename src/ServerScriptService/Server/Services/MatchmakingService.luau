--!strict
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)

local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")
local JoinQueue = Packet("JoinQueue")
local LeaveQueue = Packet("LeaveQueue")

local TICK_SECONDS = 0.5
local ZONE_TAG = "JoeZone"
local QUEUE_ZONE_KIND = "Queue"

local MatchmakingService = {}

local log = Log.new("MatchmakingService")
local queued: { Player } = {}
local inQueue: { [Player]: boolean } = {}
local fillTimer: TimerKit.Timer? = nil
local soloTimer: TimerKit.Timer? = nil
local open = true
local zoneJoined: { [Player]: boolean } = {}
-- Set by Leave while standing in the zone, so the next tick doesn't re-queue them on the spot.
local optedOut: { [Player]: boolean } = {}

local function indexOf(player: Player): number?
	return table.find(queued, player)
end

local function snapshotFor(player: Player): { [string]: any }
	local timer = fillTimer or soloTimer
	return {
		inQueue = inQueue[player] == true,
		size = #queued,
		needed = RoundConfig.Party.MinPlayers,
		max = RoundConfig.Party.MaxPlayers,
		open = open,
		startsIn = if timer then TimerKit.Remaining(timer) else nil,
	}
end

local function queueZones(): { BasePart }
	local zones = {}
	for _, instance in CollectionService:GetTagged(ZONE_TAG) do
		if
			instance:IsA("BasePart")
			and instance:GetAttribute("ZoneKind") == QUEUE_ZONE_KIND
			and instance:IsDescendantOf(workspace)
		then
			table.insert(zones, instance)
		end
	end
	return zones
end

local function isInside(zone: BasePart, point: Vector3): boolean
	local offset = zone.CFrame:PointToObjectSpace(point)
	local half = zone.Size / 2
	return math.abs(offset.X) <= half.X and math.abs(offset.Y) <= half.Y and math.abs(offset.Z) <= half.Z
end

local function standingInZone(player: Player, zones: { BasePart }): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return false
	end
	for _, zone in zones do
		if isInside(zone, root.Position) then
			return true
		end
	end
	return false
end

local function broadcast()
	for _, player in Players:GetPlayers() do
		QueueState:FireClient(player, snapshotFor(player))
	end
end

local function refreshTimers()
	local size = #queued
	if size >= RoundConfig.Party.MinPlayers then
		soloTimer = nil
		if not fillTimer then
			fillTimer = TimerKit.Start(RoundConfig.Party.FillSeconds)
		end
		return
	end

	fillTimer = nil
	if size == 1 and RoundConfig.Party.AllowSolo then
		if not soloTimer then
			soloTimer = TimerKit.Start(RoundConfig.Party.SoloFallbackSeconds)
		end
		return
	end
	soloTimer = nil
end

function MatchmakingService:IsQueued(player: Player): boolean
	return inQueue[player] == true
end

function MatchmakingService:QueueSize(): number
	return #queued
end

function MatchmakingService:Add(player: Player): boolean
	if not open or inQueue[player] then
		return false
	end
	if #queued >= RoundConfig.Party.MaxPlayers then
		return false
	end

	inQueue[player] = true
	table.insert(queued, player)
	refreshTimers()
	broadcast()
	return true
end

function MatchmakingService:Remove(player: Player): boolean
	local index = indexOf(player)
	if not index then
		inQueue[player] = nil
		return false
	end

	table.remove(queued, index)
	inQueue[player] = nil
	zoneJoined[player] = nil
	refreshTimers()
	broadcast()
	return true
end

-- Closed while a round is running or ending; RoundService reopens it after the lobby cooldown.
function MatchmakingService:SetOpen(isOpen: boolean)
	if open == isOpen then
		return
	end
	open = isOpen
	if not isOpen then
		table.clear(queued)
		table.clear(inQueue)
		table.clear(zoneJoined)
		fillTimer = nil
		soloTimer = nil
	end
	broadcast()
end

function MatchmakingService:IsOpen(): boolean
	return open
end

-- The party to start with, or nil if the queue is not ready. Full party starts immediately;
-- otherwise a countdown has to have expired.
function MatchmakingService:TakeReadyParty(): { Player }?
	if not open then
		return nil
	end

	local size = #queued
	local ready = false
	if size >= RoundConfig.Party.MaxPlayers then
		ready = true
	elseif size >= RoundConfig.Party.MinPlayers then
		ready = fillTimer ~= nil and TimerKit.IsDone(fillTimer)
	elseif size == 1 and RoundConfig.Party.AllowSolo then
		ready = soloTimer ~= nil and TimerKit.IsDone(soloTimer)
	end

	if not ready then
		return nil
	end

	local party = table.clone(queued)
	table.clear(queued)
	table.clear(inQueue)
	table.clear(zoneJoined)
	fillTimer = nil
	soloTimer = nil
	broadcast()
	return party
end

-- Standing in a queue zone is the queue: walking in joins, walking out leaves. Players who
-- queued some other way (Play Again) are left alone when they are outside it.
function MatchmakingService:_syncQueueZones()
	local zones = queueZones()
	for _, player in Players:GetPlayers() do
		if not standingInZone(player, zones) then
			optedOut[player] = nil
			if zoneJoined[player] then
				self:Remove(player)
			end
		elseif not inQueue[player] and not optedOut[player] and self:Add(player) then
			zoneJoined[player] = true
		end
	end
end

function MatchmakingService:Init() end

function MatchmakingService:Start()
	PacketGuard.connect(RequestQueue, "RequestQueue", 1, function(player)
		QueueState:FireClient(player, snapshotFor(player))
	end)

	JoinQueue.OnServerEvent:Connect(function(player)
		self:Add(player)
	end)

	LeaveQueue.OnServerEvent:Connect(function(player)
		if self:Remove(player) then
			optedOut[player] = true
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		self:Remove(player)
		optedOut[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			self:_syncQueueZones()

			local RoundService = Loader.RoundService
			if not RoundService or not RoundService:CanStart() then
				continue
			end

			local party = self:TakeReadyParty()
			if party then
				log:Info("starting a round with %d player(s)", #party)
				RoundService:StartRound(party)
			end
		end
	end)
end

return MatchmakingService
