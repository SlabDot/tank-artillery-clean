--!strict
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local GameModes = require(ReplicatedStorage.Shared.Util.GameModes)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)

local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")
local JoinQueue = Packet("JoinQueue")
local LeaveQueue = Packet("LeaveQueue")
local StartPractice = Packet("StartPractice")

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
	return (if type(data) == "table" then GameModes.Parse(data.mode) else nil) or RoundConfig.DefaultMode
end

local function canJoin(player: Player, mode: RoundConfig.ModeId): boolean
	local maxLevel = RoundConfig.Modes[mode].maxLevel
	if not maxLevel then
		return true
	end
	local xp = tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0
	return (PlayerLevel.FromXp(xp)) <= maxLevel
end

local function groupOf(player: Player): { Player }
	local PartyService = Loader.PartyService
	return if PartyService then PartyService:GetGroup(player) else { player }
end

-- Party members must share a team, so whole parties are packed into teams largest first.
local function seatTeams(players: { Player }, teamSize: number): ({ Player }, boolean)
	local groups: { { Player } } = {}
	local seen: { [Player]: boolean } = {}
	for _, player in players do
		if not seen[player] then
			local group = {}
			for _, member in groupOf(player) do
				if table.find(players, member) and not seen[member] then
					seen[member] = true
					table.insert(group, member)
				end
			end
			table.insert(groups, group)
		end
	end
	table.sort(groups, function(a, b)
		return #a > #b
	end)
	local teams: { { Player } } = { {}, {} }
	for _, group in groups do
		local target = if #teams[1] + #group <= teamSize and #teams[1] <= #teams[2] then teams[1] else teams[2]
		if #target + #group > teamSize then
			target = if target == teams[1] then teams[2] else teams[1]
		end
		table.move(group, 1, #group, #target + 1, target)
	end
	local seating = table.clone(teams[1])
	table.move(teams[2], 1, #teams[2], #seating + 1, seating)
	return seating, #teams[1] <= teamSize and #teams[2] <= teamSize
end

local function snapshotFor(player: Player): { [string]: any }
	local mode = queueMode[player] or lastMode[player] or RoundConfig.DefaultMode
	local config = RoundConfig.Modes[mode]
	local timer = fillTimers[mode] or (if mode == RoundConfig.DefaultMode then soloTimer else nil)
	local sizes, allowed = {}, {}
	for _, id in RoundConfig.ModeOrder do
		sizes[id] = #queues[id]
		allowed[id] = canJoin(player, id)
	end
	return {
		mode = mode,
		sizes = sizes,
		allowed = allowed,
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

local function refreshTimers(mode: RoundConfig.ModeId)
	local config = RoundConfig.Modes[mode]
	local size = #queues[mode]
	if size >= config.minPlayers and size < config.maxPlayers then
		soloTimer = nil
		if not fillTimers[mode] then
			fillTimers[mode] = TimerKit.Start(Loader.StudioTestService:CapWait(RoundConfig.Party.FillSeconds))
		end
		return
	end

	fillTimers[mode] = nil
	if mode == RoundConfig.DefaultMode and size == 1 and RoundConfig.Party.AllowSolo then
		if not soloTimer then
			soloTimer = TimerKit.Start(Loader.StudioTestService:CapWait(RoundConfig.Party.SoloFallbackSeconds))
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

-- A party queues as one: only its leader may queue it, and every member must be allowed in the mode.
function MatchmakingService:Add(player: Player, mode: RoundConfig.ModeId?): boolean
	local target = mode or RoundConfig.DefaultMode
	local group = groupOf(player)
	if not open or group[1] ~= player or queueMode[player] == target then
		return false
	end
	for _, member in group do
		if not canJoin(member, target) then
			return false
		end
	end
	local config = RoundConfig.Modes[target]
	local seats = if config.teamSize > 0 then config.teamSize else config.maxPlayers
	if #group > seats or #queues[target] + #group > config.maxPlayers then
		return false
	end
	if config.teamSize > 0 then
		local trial = table.clone(queues[target])
		table.move(group, 1, #group, #trial + 1, trial)
		local _, fits = seatTeams(trial, config.teamSize)
		if not fits then
			return false
		end
	end

	for _, member in group do
		detach(member)
		queueMode[member] = target
		lastMode[member] = target
		table.insert(queues[target], member)
	end
	refreshTimers(target)
	broadcast()
	return true
end

function MatchmakingService:Remove(player: Player): boolean
	local removed = false
	for _, member in groupOf(player) do
		zoneJoined[member] = nil
		removed = detach(member) ~= nil or removed
	end
	if not removed then
		return false
	end
	broadcast()
	return true
end

-- Drops any queued party whose membership changed since it queued.
function MatchmakingService:_checkParties()
	for player, mode in table.clone(queueMode) do
		for _, member in groupOf(player) do
			if queueMode[member] ~= mode then
				self:Remove(player)
				break
			end
		end
	end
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
			local party = if config.teamSize > 0
				then (seatTeams(queues[mode], config.teamSize))
				else table.clone(queues[mode])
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

function MatchmakingService:_autoQueue()
	if not open then
		return
	end
	for _, player in Players:GetPlayers() do
		if not queueMode[player] and player:GetAttribute("DataLoaded") == true then
			self:Add(player, RoundConfig.DefaultMode)
		end
	end
end

-- Training Camp (solo) and Practice Duels (against a bot) skip the queue when no round is running.
function MatchmakingService:StartPractice(player: Player, kind: any): boolean
	local RoundService = Loader.RoundService
	if not open or queueMode[player] or #groupOf(player) > 1 or not RoundService or not RoundService:CanStart() then
		return false
	end
	if kind == "Bot" then
		local BotService = Loader.BotService
		return BotService ~= nil and BotService:StartDuel(player)
	end
	if kind ~= "Solo" then
		return false
	end
	log:Info("starting a training round for %s", player.Name)
	return RoundService:StartRound({ player }, nil, RoundConfig.DefaultMode)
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

	StartPractice.OnServerEvent:Connect(function(player: Player, data: any)
		self:StartPractice(player, if type(data) == "table" then data.kind else nil)
	end)

	LeaveQueue.OnServerEvent:Connect(function(player)
		if self:Remove(player) then
			optedOut[player] = true
		end
	end)

	local PartyService = Loader.PartyService
	if PartyService then
		PartyService.Changed:Connect(function()
			self:_checkParties()
		end)
	end

	Players.PlayerRemoving:Connect(function(player)
		self:Remove(player)
		optedOut[player] = nil
		lastMode[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			self:_syncQueueZones()
			if GameConfig.Debug.AutoPlay then
				self:_autoQueue()
			end

			local RoundService = Loader.RoundService
			if not RoundService or not RoundService:CanStart() then
				continue
			end

			local party, mode = self:TakeReadyParty()
			if not party or not mode then
				continue
			end
			log:Info("starting a %s round with %d player(s)", mode, #party)
			if #party == 1 and Loader.StudioTestService:SoloQueueKind() == "Bot" then
				Loader.BotService:StartDuel(party[1])
			else
				RoundService:StartRound(party, nil, mode)
			end
		end
	end)
end

return MatchmakingService
