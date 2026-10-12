--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PacketGuard = require(ServerScriptService.Modules.Core.PacketGuard)
local RoundConfig = require(ReplicatedStorage.Shared.Config.Match.RoundConfig)
local BotIdentity = require(ReplicatedStorage.Shared.Util.Match.BotIdentity)
local GameModes = require(ReplicatedStorage.Shared.Util.Match.GameModes)
local Log = require(ReplicatedStorage.Shared.Util.Core.Log)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.Data.PlayerLevel)
local ServerRole = require(ReplicatedStorage.Shared.Util.Match.ServerRole)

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
local GUIDE_ATTRIBUTE = "LobbyGuide"
local IN_MATCH_ATTRIBUTE = "InMatch"
local QUEUE_MODE_ATTRIBUTE = "QueueMode"
local CHALLENGE_SECONDS = 20
local ACTION_GAP = 0.5
local CHALLENGE_GAP = 3
-- Bots seated by a room take ids from here down, apart from the queue's and the practice bot's.
local FIRST_BOT_ID = -300

-- Games players set up in this lobby: a host-run room anyone (or only the host's friends) can join, started by the
-- host with bots in the empty seats if they want, and one-tap 1v1 challenges. Both play here as "Custom" matches,
-- which pay like practice so friends can't trade wins.
local RoomService = {}

type Room = {
	id: number,
	host: Player,
	mode: RoundConfig.ModeId,
	friends: boolean,
	bots: boolean,
	members: { Player },
}

local log = Log.new("RoomService")
local rooms: { [number]: Room } = {}
local roomOf: { [Player]: Room } = {}
local lastRoomId = 0
local lastAction: { [Player]: number } = {}
local lastChallenge: { [Player]: number } = {}
-- challenges[target][challenger] = when the offer runs out
local challenges: { [Player]: { [Player]: number } } = {}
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
		and player:GetAttribute(GUIDE_ATTRIBUTE) == nil
		and player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true
end

-- Why `player` can't make, join or start a game right now, or nil when they can.
local function whyNot(player: Player): string?
	if player:GetAttribute("DataLoaded") ~= true then
		return "Still loading - try again in a second"
	elseif player:GetAttribute(GUIDE_ATTRIBUTE) ~= nil then
		return "Finish the tutorial first"
	elseif player:GetAttribute(IN_MATCH_ATTRIBUTE) == true then
		return "You're in a match - finish it first"
	end
	return nil
end

local function seatsOf(mode: RoundConfig.ModeId): number
	return RoundConfig.Modes[mode].maxPlayers
end

-- Team modes keep each party on one side: parties in join order, each onto the side with fewer players.
local function teamsOf(room: Room): { [Player]: number }
	local teams: { [Player]: number } = {}
	if not GameModes.IsTeams(room.mode) then
		return teams
	end
	local counts = { 0, 0 }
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
	return teams
end

local function snapshot(): { [string]: any }
	local list = {}
	for _, room in rooms do
		local members = {}
		local teams = teamsOf(room)
		for _, member in room.members do
			table.insert(members, { userId = member.UserId, name = member.DisplayName, team = teams[member] or 0 })
		end
		table.insert(list, {
			id = room.id,
			hostId = room.host.UserId,
			hostName = room.host.DisplayName,
			mode = room.mode,
			friends = room.friends,
			bots = room.bots,
			members = members,
			max = seatsOf(room.mode),
		})
	end
	table.sort(list, function(a, b)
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
	if #room.members == 0 then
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
			return if #group > 1 and member ~= group[1] then `{member.DisplayName}: {reason}` else reason
		end
	end
	return nil
end

local function create(player: Player, mode: any, friends: any, bots: any)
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
	if #group > seatsOf(mode :: RoundConfig.ModeId) then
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
		members = {},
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
	if #room.members + #group > seatsOf(room.mode) then
		notify(player, if #group > 1 then "Not enough seats for your party" else "That game is full")
		return
	end
	if room.friends and not invited and not isFriend(player, room.host) then
		notify(player, `Only {room.host.DisplayName}'s friends can join that game`)
		return
	end
	if not rooms[room.id] or #room.members + #group > seatsOf(room.mode) then
		return
	end
	for _, member in group do
		enter(member, room)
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

-- The seats of a room's match: players split across two teams in team modes, bots in whatever seats are left.
local function seatsFor(room: Room): { any }
	local mode = room.mode
	local teams = GameModes.IsTeams(mode)
	local sides = teamsOf(room)
	local seats: { any } = {}
	for _, member in room.members do
		table.insert(seats, { player = member, team = sides[member] or 0 })
	end
	local open = seatsOf(mode) - #room.members
	if room.bots and open > 0 then
		local total = 0
		for _, member in room.members do
			total += levelOf(member)
		end
		local level = math.max(1, math.floor(total / math.max(1, #room.members)))
		local counts = { 0, 0 }
		for _, seat in seats do
			if seat.team > 0 then
				counts[seat.team] += 1
			end
		end
		for _, bot in BotIdentity.Make(open, level, FIRST_BOT_ID) do
			local team = 0
			if teams then
				team = if counts[1] <= counts[2] then 1 else 2
				counts[team] += 1
			end
			table.insert(seats, { bot = bot, team = team })
		end
	end
	return seats
end

local function start(player: Player)
	local room = roomOf[player]
	if not room or room.host ~= player then
		return
	end
	for _, member in room.members do
		if not free(member) then
			notify(player, `{member.DisplayName} isn't ready`)
			return
		end
	end
	local seats = seatsFor(room)
	if #seats < 2 then
		notify(player, "Wait for someone to join, or turn bots on")
		return
	end
	local RoundService = Loader.RoundService
	if not RoundService:CanStart() then
		notify(player, "The arena is busy - try again in a moment")
		return
	end
	local members = table.clone(room.members)
	close(room)
	broadcast()
	if not RoundService:StartMatch(room.mode, seats, "Custom") then
		for _, member in members do
			notify(member, "Couldn't start the game - try again")
		end
		return
	end
	log:Info("%s started their %s room with %d player(s)", player.Name, room.mode, #members)
end

local function setBots(player: Player, bots: any)
	local room = roomOf[player]
	if room and room.host == player then
		room.bots = bots == true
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
	for _, who in { player, from } do
		RoomService:Leave(who)
		if Loader.MatchmakingService:IsQueued(who) then
			Loader.MatchmakingService:Remove(who, "SwitchedMode")
		end
	end
	local RoundService = Loader.RoundService
	local seats = { { player = from, team = 0 }, { player = player, team = 0 } }
	if not RoundService:CanStart() or not RoundService:StartMatch("Duel", seats, "Custom") then
		notify(player, "The arena is busy - try again in a moment")
		notify(from, "The arena is busy - try again in a moment")
	end
end

function RoomService:Init() end

function RoomService:Start()
	if ServerRole.IsMatchServer() then
		return
	end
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
			create(player, data.mode, data.friends, data.bots)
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
