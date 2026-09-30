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
local ZONE_TAG = "TankZone"
local QUEUE_ZONE_KIND = "Queue"

local MatchmakingService = {}

local log = Log.new("MatchmakingService")
local queues: { [RoundConfig.ModeId]: { Player } } = {}
local fillTimers: { [RoundConfig.ModeId]: TimerKit.Timer? } = {}
local soloTimer: TimerKit.Timer? = nil
local queueMode: { [Player]: RoundConfig.ModeId } = {}
local lastMode: { [Player]: RoundConfig.ModeId } = {}
local open = true
local zoneJoined: { [Player]: boolean } = {}
-- Set by Leave while standing in the zone, so the next tick doesn't re-queue them on the spot.
local optedOut: { [Player]: boolean } = {}

local function resetQueues()
	for _, id in RoundConfig.ModeOrder do
		queues[id] = {}
		fillTimers[id] = nil
	end
	soloTimer = nil
end

local function parseMode(data: any): RoundConfig.ModeId
	if type(data) == "table" and type(data.mode) == "string" then
		for _, id in RoundConfig.ModeOrder do
			if id == data.mode then
				return id
			end
		end
	end
	return RoundConfig.DefaultMode
end

local function snapshotFor(player: Player): { [string]: any }
	local mode = queueMode[player] or lastMode[player] or RoundConfig.DefaultMode
	local config = RoundConfig.Modes[mode]
	local timer = fillTimers[mode] or (if mode == RoundConfig.DefaultMode then soloTimer else nil)
	local sizes = {}
	for _, id in RoundConfig.ModeOrder do
		sizes[id] = #queues[id]
	end
	return {
		mode = mode,
		sizes = sizes,
		inQueue = queueMode[player] ~= nil,
		size = sizes[mode],
		needed = config.minPlayers,
		max = config.maxPlayers,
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

local function refreshTimers(mode: RoundConfig.ModeId)
	local config = RoundConfig.Modes[mode]
	local size = #queues[mode]
	if size >= config.minPlayers and size < config.maxPlayers then
		soloTimer = nil
		if not fillTimers[mode] then
			fillTimers[mode] = TimerKit.Start(RoundConfig.Party.FillSeconds)
		end
		return
	end

	fillTimers[mode] = nil
	if mode == RoundConfig.DefaultMode and size == 1 and RoundConfig.Party.AllowSolo then
		if not soloTimer then
			soloTimer = TimerKit.Start(RoundConfig.Party.SoloFallbackSeconds)
		end
		return
	end
	if mode == RoundConfig.DefaultMode then
		soloTimer = nil
	end
end

local function detach(player: Player): RoundConfig.ModeId?
	local mode = queueMode[player]
	if not mode then
		return nil
	end
	local index = table.find(queues[mode], player)
	if index then
		table.remove(queues[mode], index)
	end
	queueMode[player] = nil
	refreshTimers(mode)
	return mode
end

function MatchmakingService:IsQueued(player: Player): boolean
	return queueMode[player] ~= nil
end

function MatchmakingService:QueueSize(mode: RoundConfig.ModeId?): number
	return #queues[mode or RoundConfig.DefaultMode]
end

function MatchmakingService:Add(player: Player, mode: RoundConfig.ModeId?): boolean
	local target = mode or RoundConfig.DefaultMode
	if not open or queueMode[player] == target then
		return false
	end
	if #queues[target] >= RoundConfig.Modes[target].maxPlayers then
		return false
	end

	detach(player)
	queueMode[player] = target
	lastMode[player] = target
	table.insert(queues[target], player)
	refreshTimers(target)
	broadcast()
	return true
end

function MatchmakingService:Remove(player: Player): boolean
	zoneJoined[player] = nil
	if not detach(player) then
		return false
	end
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
		resetQueues()
		table.clear(queueMode)
		table.clear(zoneJoined)
	end
	broadcast()
end

function MatchmakingService:IsOpen(): boolean
	return open
end

-- The party and mode to start with, or nil if no queue is ready. A full queue starts immediately;
-- a partly filled one has to have its countdown expire.
function MatchmakingService:TakeReadyParty(): ({ Player }?, RoundConfig.ModeId?)
	if not open then
		return nil, nil
	end

	for _, mode in RoundConfig.ModeOrder do
		local config = RoundConfig.Modes[mode]
		local size = #queues[mode]
		local ready = false
		if size >= config.maxPlayers then
			ready = true
		elseif size >= config.minPlayers then
			local timer = fillTimers[mode]
			ready = timer ~= nil and TimerKit.IsDone(timer)
		elseif mode == RoundConfig.DefaultMode and size == 1 and RoundConfig.Party.AllowSolo then
			ready = soloTimer ~= nil and TimerKit.IsDone(soloTimer)
		end

		if ready then
			local party = table.clone(queues[mode])
			resetQueues()
			table.clear(queueMode)
			table.clear(zoneJoined)
			broadcast()
			return party, mode
		end
	end
	return nil, nil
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
		elseif not queueMode[player] and not optedOut[player] and self:Add(player, RoundConfig.DefaultMode) then
			zoneJoined[player] = true
		end
	end
end

function MatchmakingService:Init()
	resetQueues()
end

function MatchmakingService:Start()
	PacketGuard.connect(RequestQueue, "RequestQueue", 1, function(player)
		QueueState:FireClient(player, snapshotFor(player))
	end)

	JoinQueue.OnServerEvent:Connect(function(player: Player, data: any)
		self:Add(player, parseMode(data))
	end)

	LeaveQueue.OnServerEvent:Connect(function(player)
		if self:Remove(player) then
			optedOut[player] = true
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		self:Remove(player)
		optedOut[player] = nil
		lastMode[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			self:_syncQueueZones()

			local RoundService = Loader.RoundService
			if not RoundService or not RoundService:CanStart() then
				continue
			end

			local party, mode = self:TakeReadyParty()
			if party and mode then
				log:Info("starting a %s round with %d player(s)", mode, #party)
				RoundService:StartRound(party, nil, mode)
			end
		end
	end)
end

return MatchmakingService
