--!strict
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local Matchmaker = require("@game/ServerScriptService/Modules/Match/Matchmaker")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local BotIdentity = require("@game/ReplicatedStorage/Shared/Util/Match/BotIdentity")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local GameConfig = require("@game/ReplicatedStorage/Shared/Config/Core/GameConfig")
local MatchmakingConfig = require("@game/ReplicatedStorage/Shared/Config/Match/MatchmakingConfig")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")
local ChallengeConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ChallengeConfig")

local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")
local JoinQueue = Packet("JoinQueue")
local LeaveQueue = Packet("LeaveQueue")
local StartPractice = Packet("StartPractice")
local Notify = Packet("Notify")

local IN_MATCH_ATTRIBUTE = "InMatch"
local TICK_SECONDS = 0.5
-- Flood limits on the action packets (PacketGuard.burst): calls in a burst, and refills a second.
local QUEUE_BURST = 6
local QUEUE_REFILL = 1
local PRACTICE_BURST = 2
local PRACTICE_REFILL = 0.2
local ZONE_TAG = "TankZone"
local QUEUE_ZONE_KIND = "Queue"
-- Queue-fill bots take user ids from here down; BotConfig.UserId (-1) stays the practice duel's.
local FILL_BOT_FIRST_ID = -100
-- A party's co-op match against bots: StartPractice { kind = "PartyBots", difficulty }. The bots play one of these
-- StageConfig.Skills; it pays and counts like the practice duel ("Bot"), so it can't be farmed.
local PARTY_BOTS = "PartyBots"
local PARTY_BOT_SKILLS = { "Easy", "Normal", "Hard" }
local DEFAULT_PARTY_BOT_SKILL = "Normal"
-- A boss challenge (ChallengeConfig): StartPractice { kind = "Boss", challengeId }, alone or as a party, against one
-- giant bot. It too plays and pays as the practice duel; Play Again carries the challenge id in `stage`.
local BOSS = "Boss"
local SOLO_BOSS_MODE: RoundConfig.ModeId = "Duel"

-- `party` is the seated player's party leader's user id when they queued as a party.
type RoundSeat = { player: Player?, bot: BotIdentity.Identity?, team: number, party: number? }

local MatchmakingService = {}

local log = Log.new("MatchmakingService")
local queues: { [RoundConfig.ModeId]: { Player } } = {}
-- When each queued player's party joined its queue; the oldest party's wait decides when bots fill the seats.
local queuedAt: { [Player]: number } = {}
local queueMode: { [Player]: RoundConfig.ModeId } = {}
local lastMode: { [Player]: RoundConfig.ModeId } = {}
local queueScope: { [Player]: string } = {}
local lastScope: { [Player]: string } = {}
local open = true
local zoneJoined: { [Player]: boolean } = {}
-- Set by Leave while standing in the zone, so the next tick doesn't re-queue them on the spot.
local optedOut: { [Player]: boolean } = {}
-- Who each queued player queued with: if their party changes, they are no longer the group that queued.
local queuedGroup: { [Player]: { Player } } = {}
-- A party member standing in the queue zone is told once why it does not queue them, not every tick.
local zoneWarned: { [Player]: boolean } = {}
-- Play Again presses waiting for the lobby: the mode to queue for, or the practice kind to restart.
local again: {
	[Player]: { mode: RoundConfig.ModeId, practice: string?, scope: string?, stage: string?, skill: string? },
} = {}
-- The bot skill each party leader last picked for VS BOTS, so Play Again keeps it.
local lastSkill: { [Player]: string } = {}
-- Every client reads who is queued for what from these (the Play menu's Players Here list).
local QUEUE_MODE_ATTRIBUTE = "QueueMode"
local QUEUE_SCOPE_ATTRIBUTE = "QueueScope"

local function resetQueues()
	for _, id in RoundConfig.ModeOrder do
		queues[id] = {}
	end
	table.clear(queuedAt)
end

local function notify(player: Player, text: string, kind: string?)
	if player.Parent then
		Notify:FireClient(player, { text = text, kind = kind or "warn" })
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
	if RoundConfig.Modes[mode].comingSoon then
		return false
	end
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

-- Still in their first matches (MatchmakingConfig.NewPlayerMatches): bots fill their match sooner.
local function newPlayer(player: Player): boolean
	local played = tonumber(Loader.DataManager:GetValue(player, "Stats.MatchesPlayed")) or 0
	return played < MatchmakingConfig.NewPlayerMatches
end

local function anyNew(group: { Player }): boolean
	for _, member in group do
		if newPlayer(member) then
			return true
		end
	end
	return false
end

-- Studio and lone servers have only the local queue, and so does a party with a new player in it, whose match
-- starts here with bots rather than after a search across lobbies.
local function scopeFor(requested: any, group: { Player }?): string
	if not global() or (group ~= nil and anyNew(group)) then
		return "Local"
	end
	local pick = if requested == "Local" or requested == "Global" then requested else MatchmakingConfig.DefaultScope
	if pick == "Local" then
		return "Local"
	end
	return "Global"
end

-- The wait before bots fill `tickets`' match: short while a new player is among them.
local function botFillSeconds(tickets: { Matchmaker.Ticket }): number
	local seconds = MatchmakingConfig.BotFillSeconds
	for _, ticket in tickets do
		for _, userId in ticket.members do
			local member = Players:GetPlayerByUserId(userId)
			if member and newPlayer(member) then
				seconds = math.min(seconds, MatchmakingConfig.NewPlayerBotFillSeconds)
			end
		end
	end
	return Loader.StudioTestService:CapWait(seconds)
end

local function ticketOf(group: { Player }, at: number): Matchmaker.Ticket
	local members = {}
	for _, member in group do
		table.insert(members, member.UserId)
	end
	return { id = tostring(members[1]), members = members, queuedAt = at }
end

-- This server's `scope` queue for `mode` as tickets, oldest first: each queued party once, as it queued.
local function ticketsFor(mode: RoundConfig.ModeId, scope: string): { Matchmaker.Ticket }
	local tickets: { Matchmaker.Ticket } = {}
	local seen: { [Player]: boolean } = {}
	for _, player in queues[mode] do
		-- A player still on their last match's results screen is matched once that match closes.
		local busy = Loader.RoundService ~= nil and Loader.RoundService:MatchOf(player) ~= nil
		if not seen[player] and queueScope[player] == scope and not busy then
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

local function playersQueued(mode: RoundConfig.ModeId, scope: string): number
	local count = 0
	for _, player in queues[mode] do
		if queueScope[player] == scope then
			count += 1
		end
	end
	return count
end

local function levelOf(player: Player): number
	local xp = tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0
	return (PlayerLevel.FromXp(xp))
end

-- The team mode a party of `size` fills one side of on its own, for VS BOTS.
local function partyBotsMode(size: number): RoundConfig.ModeId?
	for id, config in RoundConfig.Modes do
		if config.teamSize == size and not config.comingSoon and not config.maxLevel then
			return id :: RoundConfig.ModeId
		end
	end
	return nil
end

local function partyBotSkill(requested: any): string
	return if type(requested) == "string" and table.find(PARTY_BOT_SKILLS, requested)
		then requested
		else DEFAULT_PARTY_BOT_SKILL
end

-- The smallest team mode with room for a party of `size` on one side; a lone player duels the boss.
local function bossMode(size: number): RoundConfig.ModeId?
	if size <= 1 then
		return SOLO_BOSS_MODE
	end
	local best: RoundConfig.ModeId? = nil
	for id, config in RoundConfig.Modes do
		local fits = config.teamSize >= size and config.maxPlayers > size and not config.comingSoon and not config.maxLevel
		if fits and (not best or config.teamSize < RoundConfig.Modes[best].teamSize) then
			best = id :: RoundConfig.ModeId
		end
	end
	return best
end

-- The challenge a match's boss came from, or nil when it had none.
local function challengeOf(matchId: number): string?
	for _, seat in Loader.RoundService:Roster(matchId) do
		local bot = seat.bot
		if type(bot) == "table" and type(bot.challenge) == "string" then
			return bot.challenge
		end
	end
	return nil
end

-- The party on team 1 and as many bots of `skill` on team 2, dressed like queue bots around the party's level.
local function partyBotSeats(group: { Player }, skill: string): { RoundSeat }
	local seats: { RoundSeat } = {}
	local levels = 0
	for _, member in group do
		levels += levelOf(member)
		table.insert(seats, { player = member, team = 1, party = group[1].UserId })
	end
	for _, bot in BotIdentity.Make(#group, levels / #group, FILL_BOT_FIRST_ID) do
		local seeded: any = bot
		seeded.skill = skill
		table.insert(seats, { bot = seeded, team = 2 })
	end
	return seats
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
	local scope = queueScope[player] or lastScope[player] or scopeFor(nil, group)
	local sizes, localSizes, globalSizes, allowed, fits = {}, {}, {}, {}, {}
	local ticket = ticketOf(group, 0)
	for _, id in RoundConfig.ModeOrder do
		fits[id] = Matchmaker.Fits(id, { ticket })
		localSizes[id] = playersQueued(id, "Local")
		globalSizes[id] = if global() then Loader.GlobalQueueService:Size(id) or playersQueued(id, "Global") else 0
		sizes[id] = if scope == "Global" then globalSizes[id] else localSizes[id]
		allowed[id] = canJoin(player, id)
	end
	local RoundService = Loader.RoundService
	return {
		mode = mode,
		scope = scope,
		-- Whether this server offers the global queue at all (live lobbies only).
		canGlobal = global(),
		sizes = sizes,
		localSizes = localSizes,
		globalSizes = globalSizes,
		-- A local match is being played here, so the local queue waits for it to end.
		localBusy = RoundService ~= nil and not RoundService:CanStart(),
		allowed = allowed,
		-- Whether this player's whole party fits in each mode's seats.
		fits = fits,
		inQueue = queueMode[player] ~= nil,
		size = sizes[mode],
		needed = config.minPlayers,
		max = config.maxPlayers,
		open = open,
		-- Seconds until bots fill the empty seats and the match starts.
		startsIn = Matchmaker.BotFillIn(ticketsFor(mode, scope), os.clock(), botFillSeconds(ticketsFor(mode, scope))),
		leader = group[1] == player,
		party = #group,
		-- The mode VS BOTS would start for this party (nil when it is alone or no mode fits it).
		partyBots = if #group > 1 then partyBotsMode(#group) else nil,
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

-- Players in a match have no queue UI up; each gets a fresh snapshot the moment it ends (watchMatchExit).
local broadcastQueued = false

-- Coalesced into one send per frame: several queue changes in a row re-send every lobby player's state only once.
local function broadcast()
	if broadcastQueued then
		return
	end
	broadcastQueued = true
	task.defer(function()
		broadcastQueued = false
		for _, player in Players:GetPlayers() do
			if player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true then
				QueueState:FireClient(player, snapshotFor(player))
			end
		end
	end)
end

local function watchMatchExit(player: Player)
	player:GetAttributeChangedSignal(IN_MATCH_ATTRIBUTE):Connect(function()
		if player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true and player.Parent then
			QueueState:FireClient(player, snapshotFor(player))
		end
	end)
end

local function leftQueue(player: Player, reason: string)
	local since = queuedAt[player]
	GameEvents.QueueLeft:Fire(player, reason, if since then os.clock() - since else 0)
end

local function detach(player: Player, reason: string): RoundConfig.ModeId?
	local mode = queueMode[player]
	if not mode then
		return nil
	end
	leftQueue(player, reason)
	local index = table.find(queues[mode], player)
	if index then
		table.remove(queues[mode], index)
	end
	local group = queuedGroup[player]
	if queueScope[player] == "Global" and global() and group and group[1] then
		Loader.GlobalQueueService:Withdraw(group[1])
	end
	queueScope[player] = nil
	queueMode[player] = nil
	player:SetAttribute(QUEUE_MODE_ATTRIBUTE, nil)
	player:SetAttribute(QUEUE_SCOPE_ATTRIBUTE, nil)
	queuedGroup[player] = nil
	queuedAt[player] = nil
	return mode
end

function MatchmakingService:IsQueued(player: Player): boolean
	return queueMode[player] ~= nil
end

-- A party queues as one: only its leader may queue it, and every member must be allowed in the mode. `scope` is
-- "Local" or "Global" (see MatchmakingConfig.DefaultScope); nil takes the default.
function MatchmakingService:Add(player: Player, mode: RoundConfig.ModeId?, scope: any): boolean
	local target = mode or RoundConfig.DefaultMode
	local group = groupOf(player)
	local where = scopeFor(scope, group)
	if not open or group[1] ~= player or (queueMode[player] == target and queueScope[player] == where) then
		return false
	end
	local RoundService = Loader.RoundService
	for _, member in group do
		if not canJoin(member, target) or (RoundService and RoundService:IsInRound(member)) then
			return false
		end
	end
	-- A party alone must fit the mode; the queue itself can hold more players than one match seats.
	if not Matchmaker.Fits(target, { ticketOf(group, 0) }) then
		return false
	end

	local now = os.clock()
	for _, member in group do
		detach(member, "SwitchedMode")
		queueMode[member] = target
		queueScope[member] = where
		lastScope[member] = where
		member:SetAttribute(QUEUE_MODE_ATTRIBUTE, target)
		member:SetAttribute(QUEUE_SCOPE_ATTRIBUTE, where)
		queuedGroup[member] = group
		queuedAt[member] = now
		lastMode[member] = target
		table.insert(queues[target], member)
	end
	if where == "Global" then
		Loader.GlobalQueueService:Publish(group, target)
	end
	broadcast()
	for _, member in group do
		GameEvents.QueueJoined:Fire(member)
		if member ~= player then
			notify(member, `{player.DisplayName} started a {RoundConfig.Modes[target].name} search`, "info")
		end
	end
	return true
end

-- `reason` is why the party left, for analytics: "Cancelled" (the default), "LeftZone", "Disconnected", "Matched".
function MatchmakingService:Remove(player: Player, reason: string?): boolean
	local removed = false
	local group = groupOf(player)
	for _, member in group do
		zoneJoined[member] = nil
		removed = detach(member, reason or "Cancelled") ~= nil or removed
	end
	if not removed then
		return false
	end
	if reason == nil or reason == "Cancelled" then
		for _, member in group do
			if member ~= player then
				notify(member, `{player.DisplayName} stopped the search`, "info")
			end
		end
	end
	broadcast()
	return true
end

-- A party that changes while queued is no longer the group that queued: everyone whose group changed leaves
-- the queue (the one who left and the ones who stayed), and is told why.
function MatchmakingService:_checkParties()
	for player in table.clone(queueMode) do
		local before = queuedGroup[player]
		if before and not sameGroup(before, groupOf(player)) then
			detach(player, "PartyChanged")
			zoneJoined[player] = nil
			notify(player, "Your party changed, so you left the queue")
		end
	end
	-- Always: the Play menu shows each player's party size and who leads it.
	broadcast()
end

-- Why Add would refuse this player for this mode, worded for them; nil when there is nothing to explain.
function MatchmakingService:WhyNotQueue(player: Player, mode: RoundConfig.ModeId): string?
	local group = groupOf(player)
	local config = RoundConfig.Modes[mode]
	if group[1] ~= player then
		return "Only your party leader can queue the party"
	end
	if not open then
		return "Matches are queued from the lobby"
	end
	local RoundService = Loader.RoundService
	if RoundService and RoundService:IsInRound(player) then
		return "You're in a match - you can queue when it ends"
	end
	if queueMode[player] == mode then
		return nil
	end
	if config.comingSoon then
		return `{config.name} is coming soon`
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

function MatchmakingService:IsOpen(): boolean
	return open
end

-- The local match to start, or nil if no local queue is ready: a full one at once, a partial one with bots in the
-- empty seats once its oldest party has waited MatchmakingConfig.BotFillSeconds. Only its players leave the queue.
function MatchmakingService:TakeReadyMatch(): (RoundConfig.ModeId?, { RoundSeat }?)
	if not open then
		return nil, nil
	end
	for _, mode in RoundConfig.ModeOrder do
		local tickets = ticketsFor(mode, "Local")
		local match = Matchmaker.Form(mode, tickets, os.clock(), botFillSeconds(tickets))
		if match then
			local seats = seatsOf(match)
			for _, seat in seats do
				local player = seat.player
				if player then
					local group = queuedGroup[player]
					seat.party = if group and #group > 1 and group[1] then group[1].UserId else nil
					GameEvents.MatchFound:Fire(player)
					detach(player, "Matched")
					zoneJoined[player] = nil
				end
			end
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
				self:Remove(player, "LeftZone")
			end
		elseif not queueMode[player] and not optedOut[player] and not Loader.RoundService:WatchedMatch(player) then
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

-- PLAY AGAIN on a result screen is a rematch in place (RematchService); without one (the first match) it asks for
-- the same kind of round through the lobby.
function MatchmakingService:PlayAgain(player: Player)
	if Loader.RematchService:Choose(player, "Again") then
		return
	end
	self:QueueAgain(player)
end

-- Play Again through the lobby: the same queue or practice once there. RematchService sends a player here who wants
-- to play again when too few others stayed for a rematch (`counted`: their press was already counted). False when
-- it could not, and the player is still on the result screen.
function MatchmakingService:QueueAgain(player: Player, counted: boolean?): boolean
	local group = groupOf(player)
	local RoundService = Loader.RoundService
	local match = if RoundService then RoundService:MatchOf(player) else nil
	-- The first match and its rematch go back to the lobby guide instead.
	if group[1] ~= player or queueMode[player] or not match or match.practice == "First" then
		-- The result screen shows READY! the moment it is pressed; tell it how things really stand.
		QueueState:FireClient(player, snapshotFor(player))
		return false
	end
	-- The leader's press takes the whole party along, so each member's match attempt ends in PLAY AGAIN too.
	if not counted then
		for _, member in group do
			GameEvents.PlayAgainPressed:Fire(member)
		end
	end
	local challenge = if match.practice == "Bot" then challengeOf(match.id) else nil
	local partyBots = not challenge and #group > 1 and match.practice == "Bot"
	again[player] = {
		mode = match.mode,
		scope = lastScope[player],
		practice = if challenge then BOSS elseif partyBots then PARTY_BOTS elseif #group == 1 then match.practice else nil,
		stage = if challenge then challenge elseif #group == 1 then match.stage else nil,
		skill = if partyBots then lastSkill[player] else nil,
	}
	-- The whole group leaves the result screen at once, so the next match does not wait for the round to close.
	RoundService:LeaveEnding(group)
	self:_playAgain()
	broadcast()
	return true
end

-- What `player` asked Play Again for (a match server sends them to a lobby with it); nil if they did not.
function MatchmakingService:AgainRequest(
	player: Player
): { mode: RoundConfig.ModeId, practice: string?, stage: string? }?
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
			self:Add(player, request.mode, request.scope)
		elseif RoundService:CanStart() then
			again[player] = nil
			if request.practice == "Stage" then
				self:_againStage(player, request.stage)
			elseif request.practice == PARTY_BOTS then
				self:_startPartyBotsOrSay(player, request.skill)
			elseif request.practice == BOSS then
				self:_startChallengeOrSay(player, request.stage)
			else
				self:StartPractice(player, request.practice)
			end
		end
	end
end

function MatchmakingService:StartPractice(player: Player, kind: any): boolean
	-- The first match counts in full against an easy bot, so a request can never ask for one.
	if kind == "First" then
		return false
	end
	-- Practice against bots plays right here in the lobby: no teleport. Only a lobby already running all the matches
	-- it may sends it to a match server instead.
	local RoundService = Loader.RoundService
	local roomHere = RoundService ~= nil and RoundService:CanStart()
	if global() and not roomHere then
		if queueMode[player] or #groupOf(player) > 1 or type(kind) ~= "string" then
			return false
		end
		return Loader.GlobalQueueService:StartPractice(player, kind)
	end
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
	return (RoundService:StartMatch(RoundConfig.DefaultMode, { { player = player, team = 0 } }, "Solo"))
end

-- A Campaign or Daily Challenge stage, already checked as playable by StageService. Like practice, it skips the queue.
function MatchmakingService:StartStage(player: Player, stage: StageConfig.Stage): boolean
	if queueMode[player] or #groupOf(player) > 1 then
		return false
	end
	-- A stage is played against bots, so like practice it stays in the lobby unless the lobby is full of matches.
	local RoundService = Loader.RoundService
	if global() and not (RoundService and RoundService:CanStart()) then
		return Loader.GlobalQueueService:StartStage(player, stage)
	end
	if not open or not RoundService or not RoundService:CanStart() then
		return false
	end
	return Loader.BotService:StartStage(player, stage)
end

-- Why the party `player` leads can't start VS BOTS right now, worded for them; nil when it can.
function MatchmakingService:WhyNotPartyBots(player: Player): string?
	local group = groupOf(player)
	if #group < 2 then
		return "VS BOTS is for parties - invite a friend first"
	end
	if group[1] ~= player then
		return "Only your party leader can start a match"
	end
	if not open then
		return "Matches are started from the lobby"
	end
	if not partyBotsMode(#group) then
		return `There's no team mode for a party of {#group}`
	end
	local RoundService = Loader.RoundService
	for _, member in group do
		if member:GetAttribute("DataLoaded") ~= true then
			return `{member.DisplayName} is still loading in`
		end
		if RoundService and RoundService:MatchOf(member) then
			return `{member.DisplayName} is still in a match`
		end
	end
	if not RoundService or (not RoundService:CanStart() and not global()) then
		return "A match is being played - try again when it ends"
	end
	return nil
end

-- A party's co-op match: the whole party on one side of the team mode its size fills (2v2, 3v3, 4v4), bots of
-- `skill` on the other. Only the leader starts it, with every member in the lobby and loaded; a queued party leaves
-- its queue. It plays here, or on a match server of its own when this lobby is full, and pays like practice.
function MatchmakingService:StartPartyBots(player: Player, skill: any): boolean
	if self:WhyNotPartyBots(player) then
		return false
	end
	local group = groupOf(player)
	local mode = partyBotsMode(#group)
	if not mode then
		return false
	end
	local picked = partyBotSkill(skill)
	for _, member in group do
		zoneJoined[member] = nil
		detach(member, "SwitchedMode")
	end
	local seats = partyBotSeats(group, picked)
	local RoundService = Loader.RoundService
	local started = false
	if RoundService:CanStart() then
		started = (RoundService:StartMatch(mode, seats, "Bot"))
	elseif global() then
		started = Loader.GlobalQueueService:LaunchLocal(mode, seats, "Bot")
	end
	broadcast()
	if not started then
		return false
	end
	lastSkill[player] = picked
	log:Info("party of %d led by %s vs %s bots (%s)", #group, player.Name, picked, mode)
	for _, member in group do
		if member ~= player then
			notify(member, `{player.DisplayName} started a {GameModes.Name(mode)} vs bots`, "info")
		end
	end
	return true
end

function MatchmakingService:_startPartyBotsOrSay(player: Player, skill: any)
	if self:StartPartyBots(player, skill) then
		return
	end
	local reason: string? = self:WhyNotPartyBots(player)
	notify(player, reason or "Couldn't start the match - please try again")
end

-- Why `player` can't start boss challenge `challengeId` right now, worded for them; nil when they can. Alone, or as
-- a party's leader with every member in the lobby and loaded.
function MatchmakingService:WhyNotChallenge(player: Player, challengeId: any): string?
	if not ChallengeConfig.Get(challengeId) then
		return "That challenge isn't available"
	end
	local group = groupOf(player)
	if group[1] ~= player then
		return "Only your party leader can start a challenge"
	end
	if not open then
		return "Matches are started from the lobby"
	end
	if not bossMode(#group) then
		return `There's no challenge for a party of {#group}`
	end
	local RoundService = Loader.RoundService
	for _, member in group do
		if member:GetAttribute("DataLoaded") ~= true then
			return if member == player then "Still loading in - try again in a second"
				else `{member.DisplayName} is still loading in`
		end
		if RoundService and RoundService:MatchOf(member) then
			return if member == player then "You're in a match - finish it first"
				else `{member.DisplayName} is still in a match`
		end
	end
	if not RoundService or (not RoundService:CanStart() and not global()) then
		return "A match is being played - try again when it ends"
	end
	return nil
end

-- A boss challenge: the player or their whole party on one side, the challenge's boss alone on the other, its health
-- grown for each of them. A queued party leaves its queue. It plays here, or on a match server of its own when this
-- lobby is full, and pays like practice.
function MatchmakingService:StartChallenge(player: Player, challengeId: any): boolean
	if self:WhyNotChallenge(player, challengeId) then
		return false
	end
	local challenge = ChallengeConfig.Get(challengeId)
	local group = groupOf(player)
	local mode = bossMode(#group)
	if not challenge or not mode then
		return false
	end
	local teams = #group > 1
	local seats: { RoundSeat } = {}
	for _, member in group do
		zoneJoined[member] = nil
		detach(member, "SwitchedMode")
		table.insert(seats, { player = member, team = if teams then 1 else 0, party = if teams then player.UserId else nil })
	end
	local boss: any = Loader.BotService:ChallengeBot(challenge, #group)
	table.insert(seats, { bot = boss, team = if teams then 2 else 0 })
	local RoundService = Loader.RoundService
	local started = false
	if RoundService:CanStart() then
		started = (RoundService:StartMatch(mode, seats, "Bot"))
	elseif global() then
		started = Loader.GlobalQueueService:LaunchLocal(mode, seats, "Bot")
	end
	broadcast()
	if not started then
		return false
	end
	log:Info("%s challenge %s with %d player(s) (%s)", player.Name, challenge.id, #group, mode)
	for _, member in group do
		if member ~= player then
			notify(member, `{player.DisplayName} started {string.upper(challenge.name)} ({challenge.difficulty})`, "info")
		end
	end
	return true
end

function MatchmakingService:_startChallengeOrSay(player: Player, challengeId: any)
	if self:StartChallenge(player, challengeId) then
		return
	end
	local reason: string? = self:WhyNotChallenge(player, challengeId)
	notify(player, reason or "Couldn't start the challenge - please try again")
end

-- Play Again on a stage replays it, if StageService still lets this player play it.
function MatchmakingService:_againStage(player: Player, stageId: any)
	local Stages = Loader.StageService
	if Stages and type(stageId) == "string" then
		Stages:Play(player, stageId)
	end
end

-- A new player's first match: a counted 1v1 against the rookie bot. Only the server starts it, never a request.
function MatchmakingService:StartFirstMatch(player: Player): boolean
	-- A new player's first match is never a teleport: it plays here unless this lobby is full of matches.
	local RoundService = Loader.RoundService
	if global() and not (RoundService and RoundService:CanStart()) then
		return not queueMode[player] and Loader.GlobalQueueService:StartPractice(player, "First")
	end
	if not open or queueMode[player] or not RoundService or not RoundService:CanStart() then
		return false
	end
	return Loader.BotService:StartFirstMatch(player)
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
		elseif request.practice == "Stage" then
			MatchmakingService:_againStage(player, request.stage)
		elseif request.practice == PARTY_BOTS then
			MatchmakingService:_startPartyBotsOrSay(player, request.skill)
		elseif request.practice == BOSS then
			MatchmakingService:_startChallengeOrSay(player, request.stage)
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
	-- A match server never queues anyone: its players go back to a lobby.
	open = not ServerRole.IsMatchServer()
end

function MatchmakingService:Start()
	PacketGuard.connect(RequestQueue, "RequestQueue", 1, function(player)
		QueueState:FireClient(player, snapshotFor(player))
	end)

	-- Each accepted join or leave writes the cross-server queue and re-sends every lobby player the queue state, so a
	-- flood is cut off; a real player never comes close (QUEUE_BURST quick clicks, then QUEUE_REFILL a second).
	JoinQueue.OnServerEvent:Connect(function(player: Player, data: any)
		if not PacketGuard.burst(player, "Queue", QUEUE_BURST, QUEUE_REFILL) then
			return
		end
		if type(data) == "table" and data.again == true then
			self:PlayAgain(player)
			return
		end
		local mode = parseMode(data)
		if not self:Add(player, mode, if type(data) == "table" then data.scope else nil) then
			local reason = self:WhyNotQueue(player, mode)
			if reason then
				notify(player, reason)
			end
		end
	end)

	StartPractice.OnServerEvent:Connect(function(player: Player, data: any)
		if not PacketGuard.burst(player, "StartPractice", PRACTICE_BURST, PRACTICE_REFILL) then
			return
		end
		if type(data) == "table" and data.kind == PARTY_BOTS then
			self:_startPartyBotsOrSay(player, data.difficulty)
			return
		end
		if type(data) == "table" and data.kind == BOSS then
			self:_startChallengeOrSay(player, data.challengeId)
			return
		end
		-- A training round alone is started by the server (Studio tests, Play Again), never asked for by a client.
		local kind = if type(data) == "table" and data.kind ~= "Solo" then data.kind else nil
		if not self:StartPractice(player, kind) then
			local reason = self:WhyNotPractice(player)
			if reason then
				notify(player, reason)
			end
		end
	end)

	LeaveQueue.OnServerEvent:Connect(function(player)
		if not PacketGuard.burst(player, "Queue", QUEUE_BURST, QUEUE_REFILL) then
			return
		end
		if self:Remove(player, "Cancelled") then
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

	Players.PlayerAdded:Connect(watchMatchExit)
	for _, player in Players:GetPlayers() do
		watchMatchExit(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		self:Remove(player, "Disconnected")
		optedOut[player] = nil
		lastMode[player] = nil
		lastScope[player] = nil
		again[player] = nil
		lastSkill[player] = nil
		zoneWarned[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			self:_syncQueueZones()
			if GameConfig.Debug.AutoPlay and RunService:IsStudio() then
				self:_autoQueue()
			end
			self:_playAgain()

			-- Local matches start here side by side while the server has room; once it is full, a ready local
			-- match goes to a match server of its own (live lobbies only) rather than waiting.
			local RoundService = Loader.RoundService
			if not RoundService then
				continue
			end
			local room = RoundService:CanStart()
			if not room and not global() then
				continue
			end

			local mode, seats = self:TakeReadyMatch()
			if not mode or not seats then
				continue
			end
			if room then
				log:Info("starting a local %s round with %d seat(s)", mode, #seats)
				RoundService:StartMatch(mode, seats)
			else
				log:Info("this server is full; sending a %s match to its own server", mode)
				Loader.GlobalQueueService:LaunchLocal(mode, seats)
			end
		end
	end)
end

return MatchmakingService
