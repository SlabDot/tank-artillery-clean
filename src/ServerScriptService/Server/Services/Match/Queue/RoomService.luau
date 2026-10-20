--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local BotIdentity = require("@game/ReplicatedStorage/Shared/Util/Match/BotIdentity")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local GuideGate = require("@game/ReplicatedStorage/Shared/Util/Match/GuideGate")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local MatchmakingConfig = require("@game/ReplicatedStorage/Shared/Config/Match/MatchmakingConfig")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")

local RequestRooms = Packet("RequestRooms")
local RoomState = Packet("RoomState")
local RoomAction = Packet("RoomAction")
local Challenge = Packet("Challenge")
local ChallengeOffer = Packet("ChallengeOffer")
local ChallengeRespond = Packet("ChallengeRespond")
local Notify = Packet("Notify")

-- The modes a room can be made for; Beginner keeps its own level cap, so it stays a queue.
local ROOM_MODES: { [string]: boolean } = { Duel = true, Teams = true, Teams3 = true, Teams4 = true, Teams5 = true, FFA = true }
local ROOM_ATTRIBUTE = "RoomId"
local IN_MATCH_ATTRIBUTE = "InMatch"
local QUEUE_MODE_ATTRIBUTE = "QueueMode"
local CHALLENGE_SECONDS = 20
local ACTION_GAP = 0.5
local CHALLENGE_GAP = 3
-- Bots seated by a room take ids from here down, apart from the queue's and the practice bot's.
local FIRST_BOT_ID = -300
local AUTO_START_TICK = 0.5
local ROOMS = MatchmakingConfig.Rooms
local BOT_ROOMS = ROOMS.BotRooms
-- A bot-hosted game's bots take ids from here down, a block per room, apart from the bots seated at its start.
local BOT_ROOM_FIRST_ID = -1000
local BOT_ROOM_IDS = 16

-- Games players set up in this lobby: a host-run room anyone (or only the host's friends) can join, started by the
-- host with bots in the empty seats if they want, and one-tap 1v1 challenges. Both play here as "Custom" matches,
-- which pay like practice so friends can't trade wins.
local RoomService = {}

type Room = {
	id: number,
	-- Nil when a bot hosts it (MatchmakingConfig.Rooms.BotRooms), for good: players who join are guests, and the game
	-- starts by its timer.
	host: Player?,
	mode: RoundConfig.ModeId,
	friends: boolean,
	bots: boolean,
	-- The host's ArenaConfig.MapStyles pick.
	mapStyle: string?,
	members: { Player },
	-- Bots already seated in a bot-hosted game, its host first; they play in its match.
	fakes: { BotIdentity.Identity },
	-- Which BotRooms.Sizes entry a bot-hosted game was opened for.
	slot: number?,
	-- os.clock() when the room starts by itself (MatchmakingConfig.Rooms).
	startsAt: number,
}

local log = Log.new("RoomService")
local rooms: { [number]: Room } = {}
local roomOf: { [Player]: Room } = {}
local lastRoomId = 0
local nextBotRoomAt = 0
local lastAction: { [Player]: number } = {}
local lastChallenge: { [Player]: number } = {}
-- challenges[target][challenger] = when the offer runs out
local challenges: { [Player]: { [Player]: number } } = {}
-- How each custom game in play was set up, by match id, so PLAY AGAIN can start it again.
type Setup = { mode: RoundConfig.ModeId, bots: boolean, mapStyle: string?, friends: boolean? }
local setups: { [number]: Setup } = {}
-- roomInvites[target][room id] = when the invite runs out
local roomInvites: { [Player]: { [number]: number } } = {}

local function notify(player: Player, text: string)
	if player.Parent then
		Notify:FireClient(player, { text = text, kind = "warn" })
	end
end

-- The player's party, leader first, or just the player.
local function groupOf(player: Player): { Player }
	local parties = Loader.PartyService
	local group = if parties then parties:GetGroup(player) else nil
	return if type(group) == "table" and #group > 0 then group else { player }
end

-- A party member who isn't its leader is told so, with a button on the toast to leave the party.
local function leaderOnly(player: Player): boolean
	local group = groupOf(player)
	if #group <= 1 or group[1] == player then
		return false
	end
	if player.Parent then
		Notify:FireClient(player, { text = "Only your party leader can do that", kind = "warn", action = "LeaveParty" })
	end
	return true
end

local function levelOf(player: Player): number
	return (PlayerLevel.FromXp(tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0))
end

-- Free to start something here: loaded, in this lobby, not mid-tutorial, not in a match.
local function free(player: Player): boolean
	return player.Parent ~= nil
		and player:GetAttribute("DataLoaded") == true
		and not GuideGate.Busy(player)
		and player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true
end

-- Why `player` can't make, join or start a game right now, or nil when they can.
local function whyNot(player: Player): string?
	if player:GetAttribute("DataLoaded") ~= true then
		return "Still loading - try again in a second"
	elseif GuideGate.Busy(player) then
		return "Finish the tutorial first"
	elseif player:GetAttribute(IN_MATCH_ATTRIBUTE) == true then
		return "You're in a match - finish it first"
	end
	return nil
end

local function seatsOf(mode: RoundConfig.ModeId): number
	return RoundConfig.Modes[mode].maxPlayers
end

-- Team modes split a room across two sides: its seated bots first, then each party on one side, in join order, onto
-- the side with fewer. Returns each player's side, each seated bot's side (by index) and how many each side holds.
local function sidesOf(room: Room): ({ [Player]: number }, { number }, { number })
	local teams: { [Player]: number } = {}
	local fakeTeams: { number } = {}
	local counts = { 0, 0 }
	if not GameModes.IsTeams(room.mode) then
		return teams, fakeTeams, counts
	end
	for index in room.fakes do
		local side = if counts[1] <= counts[2] then 1 else 2
		fakeTeams[index] = side
		counts[side] += 1
	end
	local placed: { [Player]: boolean } = {}
	for _, member in room.members do
		if placed[member] then
			continue
		end
		local side = if counts[1] <= counts[2] then 1 else 2
		for _, mate in groupOf(member) do
			if roomOf[mate] == room and not placed[mate] then
				placed[mate] = true
				teams[mate] = side
				counts[side] += 1
			end
		end
	end
	return teams, fakeTeams, counts
end

local function occupied(room: Room): number
	return #room.members + #room.fakes
end

local function between(range: { number }): number
	return range[1] + math.random() * (range[2] - range[1])
end

-- A party keeps to one side in team modes, so it fits only if that side has room for all of it.
local function partySeats(mode: RoundConfig.ModeId): number
	local config = RoundConfig.Modes[mode]
	return if config.teamSize > 0 then config.teamSize else config.maxPlayers
end

-- Why `group` (one party, none of it in `room` yet) can't join `room`, or nil.
local function whyNoSeats(room: Room, group: { Player }): string?
	local full = if #group > 1 then "Not enough seats for your party" else "That game is full"
	if occupied(room) + #group > seatsOf(room.mode) then
		return full
	end
	if not GameModes.IsTeams(room.mode) then
		return nil
	end
	local _, _, counts = sidesOf(room)
	return if math.min(counts[1], counts[2]) + #group > partySeats(room.mode) then full else nil
end

-- True when one more of `leader`'s party fits on the side their party already holds.
local function mateFits(room: Room, leader: Player): boolean
	if occupied(room) >= seatsOf(room.mode) then
		return false
	end
	local sides, _, counts = sidesOf(room)
	local side = sides[leader]
	if not side then
		return true
	end
	return counts[side] < partySeats(room.mode)
end

local function snapshot(): { [string]: any }
	local list = {}
	for _, room in rooms do
		local members = {}
		local teams, fakeTeams = sidesOf(room)
		for _, member in room.members do
			table.insert(members, { userId = member.UserId, name = member.DisplayName, team = teams[member] or 0 })
		end
		for index, bot in room.fakes do
			table.insert(
				members,
				{ userId = bot.userId, name = bot.displayName, team = fakeTeams[index] or 0, look = bot.look }
			)
		end
		local host, bot = room.host, room.fakes[1]
		table.insert(list, {
			id = room.id,
			hostId = if host then host.UserId elseif bot then bot.userId else 0,
			hostName = if host then host.DisplayName elseif bot then bot.displayName else "",
			hostLook = if host or not bot then nil else bot.look,
			mode = room.mode,
			friends = room.friends,
			bots = room.bots,
			members = members,
			max = seatsOf(room.mode),
			startsIn = math.max(0, room.startsAt - os.clock()),
		})
	end
	-- Games players made come first; bot-hosted ones fill in below them.
	table.sort(list, function(a, b)
		local aBot, bBot = a.hostId < 0, b.hostId < 0
		if aBot ~= bBot then
			return bBot
		end
		return a.id < b.id
	end)
	return { rooms = list }
end

local function broadcast()
	RoomState:Fire(snapshot())
end

local function pruneExpired(offers: { [any]: number })
	local now = os.clock()
	for key, expires in offers do
		if expires < now then
			offers[key] = nil
		end
	end
end

local function close(room: Room)
	rooms[room.id] = nil
	for _, offers in roomInvites do
		offers[room.id] = nil
	end
	for _, member in room.members do
		if roomOf[member] == room then
			roomOf[member] = nil
			member:SetAttribute(ROOM_ATTRIBUTE, nil)
		end
	end
end

-- Takes `player` out of their room; the next member hosts if the host leaves, and an empty room closes.
function RoomService:Leave(player: Player)
	local room = roomOf[player]
	if not room then
		return
	end
	roomOf[player] = nil
	player:SetAttribute(ROOM_ATTRIBUTE, nil)
	local index = table.find(room.members, player)
	if index then
		table.remove(room.members, index)
	end
	if #room.members == 0 and room.host then
		close(room)
	elseif room.host == player then
		room.host = room.members[1]
	end
	broadcast()
end

local function enter(player: Player, room: Room)
	-- One thing at a time: a room takes the place of any queue and of any other room.
	RoomService:Leave(player)
	if Loader.MatchmakingService:IsQueued(player) then
		Loader.MatchmakingService:Remove(player, "SwitchedMode")
	end
	table.insert(room.members, player)
	roomOf[player] = room
	player:SetAttribute(ROOM_ATTRIBUTE, room.id)
end

-- Why `player`'s whole party can't come along, or nil.
local function whyNotGroup(group: { Player }): string?
	for _, member in group do
		local reason = whyNot(member)
		if reason then
			return if #group > 1 and member ~= group[1] then `{member.DisplayName} can't come along right now` else reason
		end
	end
	return nil
end

local function validStyle(styleId: any): string?
	for _, style in ArenaConfig.MapStyles do
		if style.id == styleId then
			return style.id
		end
	end
	return nil
end

local function create(player: Player, mode: any, friends: any, bots: any, terrain: any)
	if leaderOnly(player) then
		return
	end
	local group = groupOf(player)
	local reason = whyNotGroup(group)
	if reason then
		notify(player, reason)
		return
	end
	if type(mode) ~= "string" or not ROOM_MODES[mode] then
		return
	end
	if RoundConfig.Modes[mode :: RoundConfig.ModeId].comingSoon then
		notify(player, `{RoundConfig.Modes[mode :: RoundConfig.ModeId].name} is coming soon`)
		return
	end
	if #group > partySeats(mode :: RoundConfig.ModeId) then
		notify(player, `Your party of {#group} doesn't fit in that mode`)
		return
	end
	lastRoomId += 1
	local room: Room = {
		id = lastRoomId,
		host = player,
		mode = mode :: RoundConfig.ModeId,
		friends = friends == true,
		bots = bots ~= false,
		mapStyle = validStyle(terrain),
		members = {},
		fakes = {},
		startsAt = os.clock() + ROOMS.AutoStartSeconds,
	}
	rooms[room.id] = room
	for _, member in group do
		enter(member, room)
	end
	broadcast()
	log:Info("%s made a %s room", player.Name, mode)
end

local function isFriend(player: Player, other: Player): boolean
	local ok, result = pcall(function()
		return player:IsFriendsWithAsync(other.UserId)
	end)
	if not ok then
		log:Warn("IsFriendsWithAsync for a room failed: %s; treating them as not friends", tostring(result))
	end
	return ok and result == true
end

-- `invited` skips the friends-only check: the room's own players asked them in.
local function join(player: Player, roomId: any, invited: boolean?)
	local room = if type(roomId) == "number" then rooms[roomId] else nil
	if leaderOnly(player) then
		return
	end
	local group = groupOf(player)
	local reason = whyNotGroup(group)
	if reason then
		notify(player, reason)
		return
	end
	if not room or roomOf[player] == room then
		return
	end
	local full = whyNoSeats(room, group)
	if full then
		notify(player, full)
		return
	end
	local host = room.host
	if room.friends and not invited and host and not isFriend(player, host) then
		notify(player, `Only {host.DisplayName}'s friends can join that game`)
		return
	end
	-- The friend check yields, so the room and the party may have changed meanwhile.
	group = groupOf(player)
	if not rooms[room.id] or roomOf[player] == room or group[1] ~= player or whyNotGroup(group) or whyNoSeats(room, group) then
		return
	end
	for _, member in group do
		enter(member, room)
	end
	-- A bot-hosted game keeps its bot host and starts soon after a player joins it.
	if not room.host then
		room.startsAt = math.min(room.startsAt, os.clock() + BOT_ROOMS.JoinStartSeconds)
	end
	broadcast()
end

-- The player's own leave: a party leader takes the whole party out, a member must ask the leader.
local function leave(player: Player)
	if leaderOnly(player) then
		return
	end
	local room = roomOf[player]
	for _, member in groupOf(player) do
		if roomOf[member] == room then
			RoomService:Leave(member)
		end
	end
end

local function invite(player: Player, userId: any)
	local room = roomOf[player]
	local target = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
	if not room or not target or target == player or roomOf[target] == room then
		return
	end
	if leaderOnly(player) then
		return
	end
	if not free(target) then
		notify(player, `{target.DisplayName} is busy right now`)
		return
	end
	local offers = roomInvites[target] or {}
	roomInvites[target] = offers
	pruneExpired(offers)
	offers[room.id] = os.clock() + CHALLENGE_SECONDS
	ChallengeOffer:FireClient(target, {
		fromId = player.UserId,
		fromName = player.DisplayName,
		seconds = CHALLENGE_SECONDS,
		roomId = room.id,
		mode = room.mode,
	})
	Notify:FireClient(player, { text = `Invite sent to {target.DisplayName}!`, kind = "success" })
end

local function answerInvite(player: Player, roomId: any, accept: any)
	local offers = roomInvites[player]
	local expires = if offers and type(roomId) == "number" then offers[roomId] else nil
	if offers and type(roomId) == "number" then
		offers[roomId] = nil
	end
	if not expires or accept ~= true then
		return
	end
	if os.clock() > expires or not rooms[roomId] then
		notify(player, "That game isn't open any more")
		return
	end
	join(player, roomId, true)
end

-- Bots in whatever seats `seats` leave in `mode`, at the members' average level, evening out the teams.
local function addBots(seats: { any }, mode: RoundConfig.ModeId, members: { Player })
	local open = seatsOf(mode) - #seats
	if open <= 0 then
		return
	end
	local total = 0
	for _, member in members do
		total += levelOf(member)
	end
	local level = math.max(1, math.floor(total / math.max(1, #members)))
	local counts = { 0, 0 }
	for _, seat in seats do
		if seat.team > 0 then
			counts[seat.team] += 1
		end
	end
	for _, bot in BotIdentity.Make(open, level, FIRST_BOT_ID) do
		local team = 0
		if GameModes.IsTeams(mode) then
			team = if counts[1] <= counts[2] then 1 else 2
			counts[team] += 1
		end
		table.insert(seats, { bot = bot, team = team })
	end
end

-- The seats of a room's match: players split across two teams in team modes, bots in whatever seats are left.
local function seatsFor(room: Room): { any }
	local sides, fakeTeams = sidesOf(room)
	local seats: { any } = {}
	for _, member in room.members do
		table.insert(seats, { player = member, team = sides[member] or 0 })
	end
	for index, bot in room.fakes do
		table.insert(seats, { bot = bot, team = fakeTeams[index] or 0 })
	end
	if room.bots then
		addBots(seats, room.mode, room.members)
	end
	return seats
end

-- The host's START, or the room's timer running out (`auto`), which waits quietly until the room can start.
local function startRoom(room: Room, auto: boolean)
	-- Only the host presses START; a bot-hosted game starts by its timer alone.
	local player = room.host
	if #room.members == 0 or (not auto and not player) then
		return
	end
	local function tell(text: string)
		if not auto and player then
			notify(player, text)
		end
	end
	for _, member in room.members do
		if not free(member) then
			tell(`{member.DisplayName} isn't ready`)
			return
		end
	end
	local seats = seatsFor(room)
	if #seats < 2 then
		tell("Wait for someone to join, or turn bots on")
		return
	end
	local RoundService = Loader.RoundService
	if not RoundService:CanStart() then
		tell("The arena is busy - try again in a moment")
		return
	end
	local members = table.clone(room.members)
	close(room)
	if room.slot then
		nextBotRoomAt = os.clock() + between(BOT_ROOMS.RespawnSeconds)
	end
	broadcast()
	local started, matchId = RoundService:StartMatch(room.mode, seats, "Custom", nil, room.mapStyle)
	if not started or not matchId then
		for _, member in members do
			notify(member, "Couldn't start the game - try again")
		end
		return
	end
	setups[matchId] = { mode = room.mode, bots = room.bots, mapStyle = room.mapStyle, friends = room.friends }
	local host = if player then player.Name else "a bot"
	log:Info("%s's %s room started with %d player(s)%s", host, room.mode, #members, if auto then " (timer)" else "")
end

local function start(player: Player)
	local room = roomOf[player]
	if room and room.host == player then
		startRoom(room, false)
	end
end

local function fullStartAt(): number
	return os.clock() + ROOMS.FullStartSeconds
end

-- The lobby's players' average level, so a bot-hosted game's bots look like the people here.
local function lobbyLevel(): number
	local total, count = 0, 0
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("DataLoaded") == true then
			total += levelOf(player)
			count += 1
		end
	end
	return if count > 0 then math.floor(total / count) else 1
end

local function openBotRoom(slot: number, size: { number })
	local mode: any = BOT_ROOMS.Modes[math.random(#BOT_ROOMS.Modes)]
	local config = RoundConfig.Modes[mode]
	if not ROOM_MODES[mode] or not config or config.comingSoon then
		return
	end
	local count = math.clamp(math.random(size[1], size[2]), 1, config.maxPlayers - 1)
	lastRoomId += 1
	local room: Room = {
		id = lastRoomId,
		host = nil,
		mode = mode,
		friends = false,
		bots = true,
		mapStyle = nil,
		members = {},
		fakes = BotIdentity.Make(count, lobbyLevel(), BOT_ROOM_FIRST_ID - lastRoomId * BOT_ROOM_IDS),
		slot = slot,
		startsAt = os.clock() + between(BOT_ROOMS.LifeSeconds),
	}
	rooms[room.id] = room
end

-- Keeps a quiet lobby's list alive: while too few player-made games are open, one bot-hosted game per BotRooms.Sizes
-- entry, a new one a few seconds after the last went.
local function refillBotRooms(): boolean
	local playerRooms = 0
	local open: { [number]: boolean } = {}
	for _, room in rooms do
		if room.host then
			playerRooms += 1
		elseif room.slot then
			open[room.slot] = true
		end
	end
	if playerRooms >= BOT_ROOMS.WhenFewerThan or os.clock() < nextBotRoomAt or #Players:GetPlayers() == 0 then
		return false
	end
	for slot, size in BOT_ROOMS.Sizes do
		if not open[slot] then
			openBotRoom(slot, size)
			nextBotRoomAt = os.clock() + 1
			return true
		end
	end
	return false
end

-- A full room cuts its wait short, and one whose time is up starts as soon as it can. A bot-hosted game nobody joined
-- closes when its time is up, as if it had started.
local function tickRooms()
	local changed = false
	for _, room in table.clone(rooms) do
		if not room.host and #room.members == 0 then
			if os.clock() >= room.startsAt then
				close(room)
				nextBotRoomAt = os.clock() + between(BOT_ROOMS.RespawnSeconds)
				changed = true
			end
		elseif occupied(room) >= seatsOf(room.mode) and room.startsAt > fullStartAt() then
			room.startsAt = fullStartAt()
			changed = true
		elseif os.clock() >= room.startsAt then
			startRoom(room, true)
		end
	end
	if refillBotRooms() or changed then
		broadcast()
	end
end

local function setBots(player: Player, bots: any)
	local room = roomOf[player]
	if room and room.host == player then
		room.bots = bots == true
		-- Turning bots on after the timer ran out gives everyone a moment before it starts.
		room.startsAt = math.max(room.startsAt, fullStartAt())
		broadcast()
	end
end

local function challenge(player: Player, userId: any)
	local target = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
	local now = os.clock()
	if not target or target == player or now - (lastChallenge[player] or 0) < CHALLENGE_GAP then
		return
	end
	lastChallenge[player] = now
	local reason = whyNot(player)
	if reason then
		notify(player, reason)
		return
	end
	if #groupOf(player) > 1 then
		Notify:FireClient(player, { text = "A 1v1 is just you - leave your party first", kind = "warn", action = "LeaveParty" })
		return
	end
	if not free(target) or #groupOf(target) > 1 or Loader.MatchmakingService:IsQueued(target) then
		notify(player, `{target.DisplayName} is busy right now`)
		return
	end
	local offers = challenges[target] or {}
	challenges[target] = offers
	pruneExpired(offers)
	offers[player] = now + CHALLENGE_SECONDS
	ChallengeOffer:FireClient(target, {
		fromId = player.UserId,
		fromName = player.DisplayName,
		seconds = CHALLENGE_SECONDS,
	})
	Notify:FireClient(player, { text = `Challenge sent to {target.DisplayName}!`, kind = "success" })
end

local function respond(player: Player, fromId: any, accept: any)
	local from = if type(fromId) == "number" then Players:GetPlayerByUserId(fromId) else nil
	local offers = challenges[player]
	local expires = if offers and from then offers[from] else nil
	if offers and from then
		offers[from] = nil
	end
	if not from or not expires then
		return
	end
	if accept ~= true then
		notify(from, `{player.DisplayName} said no this time`)
		return
	end
	if os.clock() > expires then
		notify(player, "That challenge ran out")
		return
	end
	if not free(player) or not free(from) then
		notify(player, `{from.DisplayName} is busy now`)
		return
	end
	-- Either of them may have joined a party since the challenge was sent.
	if #groupOf(player) > 1 or #groupOf(from) > 1 then
		notify(player, "A 1v1 is just you - one of you is in a party now")
		notify(from, `{player.DisplayName} can't duel - one of you is in a party now`)
		return
	end
	for _, who in { player, from } do
		RoomService:Leave(who)
		if Loader.MatchmakingService:IsQueued(who) then
			Loader.MatchmakingService:Remove(who, "SwitchedMode")
		end
	end
	local RoundService = Loader.RoundService
	local seats = { { player = from, team = 0 }, { player = player, team = 0 } }
	local started, matchId = false, nil
	if RoundService:CanStart() then
		started, matchId = RoundService:StartMatch("Duel", seats, "Custom")
	end
	if not started or not matchId then
		notify(player, "The arena is busy - try again in a moment")
		notify(from, "The arena is busy - try again in a moment")
		return
	end
	setups[matchId] = { mode = "Duel", bots = false }
end

-- The seats for playing custom game `matchId` again (RematchService): `players` in their teams, and bots (if it had
-- them) in the empty seats. Nil when it was not a custom game, or too few are left to play.
function RoomService:RematchSeats(matchId: number, players: { Player }): { any }?
	local setup = setups[matchId]
	local match = Loader.RoundService:Get(matchId)
	if not setup or not match or #players == 0 then
		return nil
	end
	local seats: { any } = {}
	for _, player in players do
		local entry = match.players[player]
		if entry then
			table.insert(seats, { player = player, team = entry.team })
		end
	end
	if setup.bots then
		addBots(seats, setup.mode, players)
	end
	return if #seats >= 2 then seats else nil
end

-- Whether custom game `matchId` came from a room only the host's friends could join.
function RoomService:IsFriendsOnly(matchId: number): boolean
	local setup = setups[matchId]
	return setup ~= nil and setup.friends == true
end

-- Custom game `matchId` is being played again as `nextId`: it keeps the room's setup.
function RoomService:Adopt(matchId: number, nextId: number)
	local setup = setups[matchId]
	if setup then
		setups[nextId] = setup
		log:Info("custom %s game %d played again as %d", setup.mode, matchId, nextId)
	end
end

-- After any party change: a party member never sits in a room their leader isn't in, and the leader's room takes
-- in members who joined the party later (when there is a seat on the party's side).
local function followParties()
	for player, room in table.clone(roomOf) do
		local leader = groupOf(player)[1]
		if leader ~= player and roomOf[leader] ~= room then
			RoomService:Leave(player)
			notify(player, "You left that game to stay with your party")
		end
	end
	for player, room in table.clone(roomOf) do
		local group = groupOf(player)
		if group[1] ~= player or #group <= 1 then
			continue
		end
		for _, mate in group do
			if roomOf[mate] == room or not free(mate) then
				continue
			end
			if mateFits(room, player) then
				enter(mate, room)
			else
				notify(player, `No seat for {mate.DisplayName} in your game`)
				notify(mate, `No seat for you in {player.DisplayName}'s game`)
			end
		end
	end
	broadcast()
end

function RoomService:Init() end

function RoomService:Start()
	GameEvents.MatchClosed:Connect(function(matchId: number)
		task.defer(function()
			setups[matchId] = nil
		end)
	end)
	if ServerRole.IsMatchServer() then
		return
	end
	local PartyService = Loader.PartyService
	if PartyService then
		PartyService.Changed:Connect(function()
			task.defer(followParties)
		end)
	end
	task.spawn(function()
		while true do
			task.wait(AUTO_START_TICK)
			local ok, err = pcall(function()
				tickRooms()
			end)
			if not ok then
				log:Error("room tick threw: %s; retrying next tick", tostring(err))
			end
		end
	end)
	PacketGuard.connect(RequestRooms, "RequestRooms", 1, function(player)
		RoomState:FireClient(player, snapshot())
	end)
	RoomAction.OnServerEvent:Connect(function(player: Player, data: any)
		local now = os.clock()
		if type(data) ~= "table" or now - (lastAction[player] or 0) < ACTION_GAP then
			return
		end
		lastAction[player] = now
		if data.action == "create" then
			create(player, data.mode, data.friends, data.bots, data.terrain)
		elseif data.action == "join" then
			join(player, data.roomId)
		elseif data.action == "leave" then
			leave(player)
		elseif data.action == "invite" then
			invite(player, data.userId)
		elseif data.action == "start" then
			start(player)
		elseif data.action == "bots" then
			setBots(player, data.bots)
		end
	end)
	Challenge.OnServerEvent:Connect(function(player: Player, data: any)
		challenge(player, if type(data) == "table" then data.userId else nil)
	end)
	ChallengeRespond.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" then
			return
		end
		if data.roomId ~= nil then
			answerInvite(player, data.roomId, data.accept)
		else
			respond(player, data.fromId, data.accept)
		end
	end)
	-- Queueing, or ending up in any match, takes a player out of their room.
	local function watch(player: Player)
		for _, name in { QUEUE_MODE_ATTRIBUTE, IN_MATCH_ATTRIBUTE } do
			player:GetAttributeChangedSignal(name):Connect(function()
				if player:GetAttribute(name) ~= nil and roomOf[player] then
					self:Leave(player)
				end
			end)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		self:Leave(player)
		challenges[player] = nil
		roomInvites[player] = nil
		for _, offers in challenges do
			offers[player] = nil
		end
		lastAction[player] = nil
		lastChallenge[player] = nil
	end)
end

return RoomService
