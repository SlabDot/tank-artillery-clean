--!strict
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local Matchmaker = require(ServerScriptService.Modules.Matchmaker)
local BotIdentity = require(ReplicatedStorage.Shared.Util.BotIdentity)
local GameModes = require(ReplicatedStorage.Shared.Util.GameModes)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)
local ServerRole = require(ReplicatedStorage.Shared.Util.ServerRole)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MatchmakingConfig = require(ReplicatedStorage.Shared.Config.MatchmakingConfig)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)

local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")
local JoinQueue = Packet("JoinQueue")
local LeaveQueue = Packet("LeaveQueue")
local StartPractice = Packet("StartPractice")
local Notify = Packet("Notify")

local TICK_SECONDS = 0.5
local ZONE_TAG = "TankZone"
local QUEUE_ZONE_KIND = "Queue"
-- Queue-fill bots take user ids from here down; BotConfig.UserId (-1) stays the practice duel's.
local FILL_BOT_FIRST_ID = -100

type RoundSeat = { player: Player?, bot: BotIdentity.Identity?, team: number }

local MatchmakingService = {}

local log = Log.new("MatchmakingService")
local queues: { [RoundConfig.ModeId]: { Player } } = {}
-- When each queued player's party joined its queue; the oldest party's wait decides when bots fill the seats.
local queuedAt: { [Player]: number } = {}
local queueMode: { [Player]: RoundConfig.ModeId } = {}
local lastMode: { [Player]: RoundConfig.ModeId } = {}
local open = true
local zoneJoined: { [Player]: boolean } = {}
-- Set by Leave while standing in the zone, so the next tick doesn't re-queue them on the spot.
local optedOut: { [Player]: boolean } = {}
-- Who each queued player queued with: if their party changes, they are no longer the group that queued.
local queuedGroup: { [Player]: { Player } } = {}
-- A party member standing in the queue zone is told once why it does not queue them, not every tick.
local zoneWarned: { [Player]: boolean } = {}
-- Play Again presses waiting for the lobby: the mode to queue for, or the practice kind to restart.
local again: { [Player]: { mode: RoundConfig.ModeId, practice: string? } } = {}

local function resetQueues()
	for _, id in RoundConfig.ModeOrder do
		queues[id] = {}
	end
	table.clear(queuedAt)
end

local function notify(player: Player, text: string)
	if player.Parent then
		Notify:FireClient(player, { text = text, kind = "warn" })
	end
end

local function sameGroup(a: { Player }, b: { Player }): boolean
	if #a ~= #b then
		return false
	end
	for _, member in a do
		if not table.find(b, member) then
			return false
		end
	end
	return true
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

-- Live lobbies queue across servers through GlobalQueueService; Studio and lone servers match here.
local function global(): boolean
	return ServerRole.UsesGlobalQueue()
end

local function botFillSeconds(): number
	return Loader.StudioTestService:CapWait(MatchmakingConfig.BotFillSeconds)
end

local function ticketOf(group: { Player }, at: number): Matchmaker.Ticket
	local members = {}
	for _, member in group do
		table.insert(members, member.UserId)
	end
	return { id = tostring(members[1]), members = members, queuedAt = at }
end

-- The queue for `mode` as tickets, oldest first: each queued party once, as it queued.
local function ticketsFor(mode: RoundConfig.ModeId): { Matchmaker.Ticket }
	local tickets: { Matchmaker.Ticket } = {}
	local seen: { [Player]: boolean } = {}
	for _, player in queues[mode] do
		if not seen[player] then
			local group = queuedGroup[player] or { player }
			for _, member in group do
				seen[member] = true
			end
			table.insert(tickets, ticketOf(group, queuedAt[player] or os.clock()))
		end
	end
	table.sort(tickets, function(a, b)
		return a.queuedAt < b.queuedAt
	end)
	return tickets
end

local function levelOf(player: Player): number
	local xp = tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0
	return (PlayerLevel.FromXp(xp))
end

-- The players and bots of `match` in seat order. Bots get believable names and levels around the players'.
local function seatsOf(match: Matchmaker.Match): { RoundSeat }
	local seats: { RoundSeat } = {}
	local levels, botCount = 0, 0
	for _, seat in match.seats do
		local player = if seat.userId then Players:GetPlayerByUserId(seat.userId) else nil
		if player then
			levels += levelOf(player)
		else
			botCount += 1
		end
		table.insert(seats, { player = player, team = seat.team })
	end
	local humans = #seats - botCount
	local bots = BotIdentity.Make(botCount, if humans > 0 then levels / humans else 1, FILL_BOT_FIRST_ID)
	local next = 1
	for _, seat in seats do
		if not seat.player then
			seat.bot = bots[next]
			next += 1
		end
	end
	return seats
end

local function snapshotFor(player: Player): { [string]: any }
	local mode = queueMode[player] or lastMode[player] or RoundConfig.DefaultMode
	local config = RoundConfig.Modes[mode]
	local group = groupOf(player)
	local sizes, allowed = {}, {}
	for _, id in RoundConfig.ModeOrder do
		sizes[id] = (if global() then Loader.GlobalQueueService:Size(id) else nil) or #queues[id]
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
		-- Seconds until bots fill the empty seats and the match starts.
		startsIn = Matchmaker.BotFillIn(ticketsFor(mode), os.clock(), botFillSeconds()),
		leader = group[1] == player,
		party = #group,
		again = again[group[1]] ~= nil,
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

local function detach(player: Player): RoundConfig.ModeId?
	local mode = queueMode[player]
	if not mode then
		return nil
	end
	local index = table.find(queues[mode], player)
	if index then
		table.remove(queues[mode], index)
	end
	local group = queuedGroup[player]
	if global() and group and group[1] then
		Loader.GlobalQueueService:Withdraw(group[1])
	end
	queueMode[player] = nil
	queuedGroup[player] = nil
	queuedAt[player] = nil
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
	-- A party alone must fit the mode; the queue itself can hold more players than one match seats.
	if not Matchmaker.Fits(target, { ticketOf(group, 0) }) then
		return false
	end

	local now = os.clock()
	for _, member in group do
		detach(member)
		queueMode[member] = target
		queuedGroup[member] = group
		queuedAt[member] = now
		lastMode[member] = target
		table.insert(queues[target], member)
	end
	if global() then
		Loader.GlobalQueueService:Publish(group, target)
	end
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
-- A party that changes while queued is no longer the group that queued: everyone whose group changed leaves
-- the queue (the one who left and the ones who stayed), and is told why.
function MatchmakingService:_checkParties()
	local changed = false
	for player in table.clone(queueMode) do
		local before = queuedGroup[player]
		if before and not sameGroup(before, groupOf(player)) then
			detach(player)
			zoneJoined[player] = nil
			changed = true
			notify(player, "Your party changed, so you left the queue")
		end
	end
	if changed then
		broadcast()
	end
end

-- Why Add would refuse this player for this mode, worded for them; nil when there is nothing to explain.
function MatchmakingService:WhyNotQueue(player: Player, mode: RoundConfig.ModeId): string?
	local group = groupOf(player)
	local config = RoundConfig.Modes[mode]
	if group[1] ~= player then
		return "Only your party leader can queue the party"
	end
	if not open then
		return "A match is being played - you can queue when it ends"
	end
	if queueMode[player] == mode then
		return nil
	end
	for _, member in group do
		if not canJoin(member, mode) then
			return `{config.name} is only for players up to level {config.maxLevel}`
		end
	end
	local seats = if config.teamSize > 0 then config.teamSize else config.maxPlayers
	if #group > seats then
		return `Your party of {#group} is too big for {config.name}`
	end
	return `{config.name} has no room for your party right now`
end

function MatchmakingService:WhyNotPractice(player: Player): string?
	if #groupOf(player) > 1 then
		return "Practice is solo - leave your party first"
	end
	if queueMode[player] then
		return "Leave the queue first"
	end
	if not open then
		return "A match is being played - try again when it ends"
	end
	return nil
end

-- Closed while a round is running or ending; RoundService reopens it after the lobby cooldown. A match server
-- never queues anyone: its players go back to a lobby to play again.
function MatchmakingService:SetOpen(isOpen: boolean)
	if ServerRole.IsMatchServer() then
		isOpen = false
	end
	if open == isOpen then
		return
	end
	open = isOpen
	if not isOpen then
		resetQueues()
		table.clear(queueMode)
		table.clear(queuedGroup)
		table.clear(zoneJoined)
	end
	broadcast()
end

function MatchmakingService:IsOpen(): boolean
	return open
end

-- The match to start, or nil if no queue is ready: a full one at once, a partial one with bots in the empty seats
-- once its oldest party has waited MatchmakingConfig.BotFillSeconds. One round runs per server, so starting one
-- empties every queue.
function MatchmakingService:TakeReadyMatch(): (RoundConfig.ModeId?, { RoundSeat }?)
	if not open then
		return nil, nil
	end
	for _, mode in RoundConfig.ModeOrder do
		local match = Matchmaker.Form(mode, ticketsFor(mode), os.clock(), botFillSeconds())
		if match then
			local seats = seatsOf(match)
			resetQueues()
			table.clear(queueMode)
			table.clear(queuedGroup)
			table.clear(zoneJoined)
			broadcast()
			return mode, seats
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
			zoneWarned[player] = nil
			if zoneJoined[player] then
				self:Remove(player)
			end
		elseif not queueMode[player] and not optedOut[player] then
			if self:Add(player, RoundConfig.DefaultMode) then
				zoneJoined[player] = true
			elseif not zoneWarned[player] then
				zoneWarned[player] = true
				local reason = self:WhyNotQueue(player, RoundConfig.DefaultMode)
				if reason then
					notify(player, reason)
				end
			end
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
-- Play Again on the end screen asks for the same kind of round once the lobby is back: the same queue, or the
-- same practice. In a party only the leader's press counts, and it brings the whole party.
function MatchmakingService:PlayAgain(player: Player)
	local group = groupOf(player)
	local RoundService = Loader.RoundService
	if group[1] ~= player or queueMode[player] or not RoundService then
		return
	end
	again[player] = {
		mode = RoundService:GetMode(),
		practice = if #group == 1 then RoundService:PracticeKind() else nil,
	}
	self:_playAgain()
	broadcast()
end

-- What `player` asked Play Again for (a match server sends them to a lobby with it); nil if they did not.
function MatchmakingService:AgainRequest(player: Player): { mode: RoundConfig.ModeId, practice: string? }?
	return again[player]
end

function MatchmakingService:_playAgain()
	local RoundService = Loader.RoundService
	if not open or not next(again) or not RoundService or ServerRole.IsMatchServer() then
		return
	end
	for player, request in table.clone(again) do
		if not player.Parent then
			again[player] = nil
		elseif not request.practice then
			again[player] = nil
			self:Add(player, request.mode)
		elseif RoundService:CanStart() then
			again[player] = nil
			self:StartPractice(player, request.practice)
		end
	end
end

function MatchmakingService:StartPractice(player: Player, kind: any): boolean
	if global() then
		if queueMode[player] or #groupOf(player) > 1 or type(kind) ~= "string" then
			return false
		end
		return Loader.GlobalQueueService:StartPractice(player, kind)
	end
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
	return RoundService:StartMatch(RoundConfig.DefaultMode, { { player = player, team = 0 } }, "Solo")
end

-- How long a party's leader, back from a match server, waits for the party to be put back together before
-- queueing it again (or alone, if it never is). PartyService waits up to 15 s for stragglers before forming it
-- with whoever came, so this outlasts that.
local PARTY_REFORM_SECONDS = 17

local function partyReformed(leader: Player, members: { any }): boolean
	local group = groupOf(leader)
	for _, userId in members do
		local member = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
		if member and not table.find(group, member) then
			return false
		end
	end
	return true
end

-- A player back from a match server who pressed Play Again there queues again (or restarts their practice) once
-- their data has loaded. A party comes back as one and only its leader queues it, once PartyService has put it
-- back together. Teleport data comes through the client, so it is only ever a request, checked as one.
local function rejoin(player: Player)
	local data: any = player:GetJoinData().TeleportData
	local request = if type(data) == "table" and type(data.again) == "table" then data.again else nil
	local party = if type(data) == "table" and type(data.party) == "table" then data.party else nil
	if not request or (party and party.leader ~= player.UserId) then
		return
	end
	task.spawn(function()
		while player.Parent and player:GetAttribute("DataLoaded") ~= true do
			task.wait(0.5)
		end
		local members = if party and type(party.members) == "table" then party.members else {}
		local giveUp = os.clock() + PARTY_REFORM_SECONDS
		while player.Parent and os.clock() < giveUp and not partyReformed(player, members) do
			task.wait(0.5)
		end
		if not player.Parent then
			return
		end
		if request.practice == "Solo" or request.practice == "Bot" then
			MatchmakingService:StartPractice(player, request.practice)
		else
			local mode = GameModes.Parse(request.mode)
			if mode then
				MatchmakingService:Add(player, mode)
			end
		end
	end)
end

function MatchmakingService:Init()
	resetQueues()
	open = not ServerRole.IsMatchServer()
end

function MatchmakingService:Start()
	PacketGuard.connect(RequestQueue, "RequestQueue", 1, function(player)
		QueueState:FireClient(player, snapshotFor(player))
	end)

	JoinQueue.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) == "table" and data.again == true then
			self:PlayAgain(player)
			return
		end
		local mode = parseMode(data)
		if not self:Add(player, mode) then
			local reason = self:WhyNotQueue(player, mode)
			if reason then
				notify(player, reason)
			end
		end
	end)

	StartPractice.OnServerEvent:Connect(function(player: Player, data: any)
		if not self:StartPractice(player, if type(data) == "table" then data.kind else nil) then
			local reason = self:WhyNotPractice(player)
			if reason then
				notify(player, reason)
			end
		end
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

	if not ServerRole.IsMatchServer() then
		Players.PlayerAdded:Connect(rejoin)
		for _, player in Players:GetPlayers() do
			rejoin(player)
		end
	end

	Players.PlayerRemoving:Connect(function(player)
		self:Remove(player)
		optedOut[player] = nil
		lastMode[player] = nil
		again[player] = nil
		zoneWarned[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			self:_syncQueueZones()
			if GameConfig.Debug.AutoPlay then
				self:_autoQueue()
			end
			self:_playAgain()

			local RoundService = Loader.RoundService
			if global() or not RoundService or not RoundService:CanStart() then
				continue
			end

			local mode, seats = self:TakeReadyMatch()
			if not mode or not seats then
				continue
			end
			log:Info("starting a %s round with %d seat(s)", mode, #seats)
			RoundService:StartMatch(mode, seats)
		end
	end)
end

return MatchmakingService
