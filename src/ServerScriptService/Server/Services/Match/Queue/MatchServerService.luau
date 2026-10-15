--!strict
local TeleportService = game:GetService("TeleportService")
-- Runs a reserved match server: reads the roster a lobby filed for it, holds a waiting room while its players
-- arrive (bots appear to join one by one too), starts the round (bots take the seats of anyone who never came),
-- and sends everyone back to a lobby when it ends, carrying a Play Again request with them. PLAY AGAIN on its result
-- screen is RematchService's, which starts the rematch here and hands the new round back (SetRound).
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local UserService = game:GetService("UserService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Matchmaker = require("@game/ServerScriptService/Modules/Match/Matchmaker")
local QueueStore = require("@game/ServerScriptService/Modules/Match/QueueStore")
local Teleporter = require("@game/ServerScriptService/Modules/Match/Teleporter")
local BotIdentity = require("@game/ReplicatedStorage/Shared/Util/Match/BotIdentity")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local MatchmakingConfig = require("@game/ReplicatedStorage/Shared/Config/Match/MatchmakingConfig")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local StudioConfig = require("@game/ReplicatedStorage/Shared/Config/Core/StudioConfig")

local MatchWaiting = Packet("MatchWaiting")
local Notify = Packet("Notify")

local GLOBAL = MatchmakingConfig.Global
local RETRY_HOME_SECONDS = 3
-- A trip home that keeps failing tells the player after this many tries, and keeps trying.
local RETRY_HOME_WARN = 5
local TICK_SECONDS = 0.5
-- Bots standing in for players who never arrived take ids below the queue-fill bots'.
local STAND_IN_FIRST_ID = -200
local DATA_WAIT_SECONDS = 10
local IN_PARTY_ATTRIBUTE = "InParty"
-- The party leader's user id, so a member's PLAY AGAIN can wait for the leader instead of splitting the party.
local PARTY_LEADER_ATTRIBUTE = "PartyLeader"
local RESEND_SECONDS = 2

type Seat = {
	userId: number?,
	team: number,
	bot: BotIdentity.Identity?,
	-- The leader's user id when the seat came as part of a party.
	party: number?,
	name: string,
	-- When a bot appears to join the waiting room (os.clock); players join when they arrive.
	joinAt: number?,
}
type Phase = "Waiting" | "Starting" | "Playing" | "Leaving"

local MatchServerService = {}

local log = Log.new("MatchServerService")
local mode: RoundConfig.ModeId = RoundConfig.DefaultMode
local kind: string? = nil
-- The StageConfig stage a "Stage" match server was reserved for.
local stage: string? = nil
-- The round this server plays (the latest, after a rematch); nil before it starts and while a rematch switches.
local roundMatchId: number? = nil
local seats: { Seat } = {}
local phase: Phase = "Waiting"
local startsAt = 0
local sentHome: { [Player]: boolean } = {}
-- Each player's Medals when their data loaded here, so the trip home can tell the lobby what they gained.
local arrivedWith: { [Player]: number } = {}
local homeTries: { [Player]: number } = {}

local function inRoster(player: Player): boolean
	for _, seat in seats do
		if seat.userId == player.UserId then
			return true
		end
	end
	return false
end

local function arrived(seat: Seat): boolean
	if seat.bot then
		return seat.joinAt ~= nil and os.clock() >= seat.joinAt
	end
	local player = if seat.userId then Players:GetPlayerByUserId(seat.userId) else nil
	return player ~= nil
end

local function levelOf(seat: Seat): number?
	if seat.bot then
		return seat.bot.level
	end
	local player = if seat.userId then Players:GetPlayerByUserId(seat.userId) else nil
	if not player or player:GetAttribute("DataLoaded") ~= true then
		return nil
	end
	return (PlayerLevel.FromXp(tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0))
end

local function payload(): { [string]: any }
	local list = {}
	for _, seat in seats do
		local bot = seat.bot
		local joined = phase ~= "Waiting" or arrived(seat)
		table.insert(list, {
			-- A bot keeps its own (negative) id, so nothing on the client can tell it from a player's seat.
			userId = if bot then bot.userId else seat.userId,
			name = seat.name,
			level = if joined then levelOf(seat) else nil,
			look = if bot then bot.look else nil,
			team = seat.team,
			joined = joined,
		})
	end
	return { phase = phase, mode = mode, startsAt = startsAt, seats = list }
end

local function broadcast()
	MatchWaiting:Fire(payload())
end

local function noteArrival(player: Player)
	task.spawn(function()
		-- No time limit: a profile teleported in often waits on the lobby's session lock, and a reading taken any
		-- later than arrival would hide what this match paid.
		while player.Parent and player:GetAttribute("DataLoaded") ~= true do
			task.wait(0.5)
		end
		local medals = if player.Parent then tonumber(Loader.DataManager:GetValue(player, "Medals")) else nil
		if medals and arrivedWith[player] == nil then
			arrivedWith[player] = medals
		end
		log:Debug("%s arrived with %s medals", player.Name, tostring(medals))
	end)
end

local function sendHome(players: { Player }, data: { [string]: any }?)
	local leaving = {}
	for _, player in players do
		if player.Parent and not sentHome[player] then
			sentHome[player] = true
			table.insert(leaving, player)
		end
	end
	if #leaving == 0 or not ServerRole.CanTeleport() then
		return
	end
	-- One teleport carries one table for the whole group, so the Medals each gained go keyed by user id; the lobby
	-- only uses them to animate its counter.
	local gained: { [string]: number } = {}
	for _, player in leaving do
		local before = arrivedWith[player]
		local now = tonumber(Loader.DataManager:GetValue(player, "Medals"))
		if before and now and now > before then
			gained[tostring(player.UserId)] = now - before
		end
		log:Debug("sending %s home: medals %s -> %s", player.Name, tostring(before), tostring(now))
	end
	if next(gained) then
		local carried = table.clone(data or {})
		carried.medalsGained = gained
		data = carried
	end
	task.spawn(function()
		-- A failed teleport must not strand them here: the round's close sends them again.
		if not Teleporter.ToLobby(leaving, data) then
			for _, player in leaving do
				sentHome[player] = nil
			end
		end
	end)
end

-- Display names for the players still on their way, so the waiting room can show who is coming.
local function namesOf(userIds: { number }): { [number]: string }
	local names: { [number]: string } = {}
	if #userIds == 0 then
		return names
	end
	local ok, infos = pcall(function()
		return UserService:GetUserInfosByUserIdsAsync(userIds)
	end)
	if ok and type(infos) == "table" then
		for _, info in infos :: any do
			names[info.Id] = info.DisplayName
		end
	else
		log:Warn("display names for the incoming roster failed: %s", tostring(infos))
	end
	return names
end

local function seatsOf(roster: QueueStore.Roster): { Seat }
	local ids = {}
	for _, seat in roster.seats do
		if type(seat.userId) == "number" then
			table.insert(ids, seat.userId)
		end
	end
	local names = namesOf(ids)
	local list: { Seat } = {}
	local random = Random.new()
	for _, seat in roster.seats do
		local bot = if type(seat.bot) == "table" then seat.bot else nil
		local join = GLOBAL.BotJoinSeconds
		table.insert(list, {
			userId = if bot then nil else seat.userId,
			team = tonumber(seat.team) or 0,
			bot = bot,
			party = if type(seat.party) == "number" then seat.party else nil,
			name = if bot then bot.displayName else names[seat.userId or 0] or "Player",
			joinAt = if bot then os.clock() + random:NextNumber(join.Min, join.Max) else nil,
		})
	end
	return list
end

-- Studio has no lobby to file a roster: you and whoever else joined, with bots in the rest of the seats.
local function fakeRoster(): QueueStore.Roster?
	while #Players:GetPlayers() == 0 do
		Players.PlayerAdded:Wait()
	end
	local modeAttribute = workspace:GetAttribute("StudioFakeMatchMode")
	local fakeMode: RoundConfig.ModeId = (
		GameModes.Parse(if type(modeAttribute) == "string" then modeAttribute else StudioConfig.FakeMatchMode)
		or RoundConfig.DefaultMode
	) :: any
	local members = {}
	for _, player in Players:GetPlayers() do
		table.insert(members, player.UserId)
	end
	local tickets = { { id = "studio", members = members, queuedAt = 0 } }
	local open = RoundConfig.Modes[fakeMode].maxPlayers - #members
	for index, userId in StudioConfig.FakeNoShowIds do
		if index > open then
			break
		end
		table.insert(tickets, { id = `noshow{index}`, members = { userId }, queuedAt = index })
	end
	local seated = Matchmaker.Seat(fakeMode, tickets)
	local botCount = 0
	for _, seat in seated do
		botCount += if seat.userId then 0 else 1
	end
	local bots = BotIdentity.Make(botCount, 5, -100)
	local list = {}
	for _, seat in seated do
		local bot = if seat.userId then nil else table.remove(bots)
		table.insert(list, { userId = seat.userId, team = seat.team, bot = bot })
	end
	return { mode = fakeMode, seats = list }
end

local function loadRoster(): QueueStore.Roster?
	if not ServerRole.CanTeleport() then
		return fakeRoster()
	end
	local deadline = os.clock() + GLOBAL.RosterWaitSeconds
	while os.clock() < deadline do
		local roster = QueueStore.Roster(game.PrivateServerId)
		if roster then
			return roster
		end
		task.wait(1)
	end
	return nil
end

local function everyoneHere(): boolean
	for _, seat in seats do
		if not seat.bot and not arrived(seat) then
			return false
		end
	end
	return true
end

local function dataReady(): boolean
	for _, seat in seats do
		local player = if seat.userId then Players:GetPlayerByUserId(seat.userId) else nil
		if player and player:GetAttribute("DataLoaded") ~= true then
			return false
		end
	end
	return true
end

-- The round's seats: the players who came, and a bot in everyone else's seat.
local function roundSeats(): { { player: Player?, bot: any?, team: number, party: number? } }
	local function seated(seat: Seat): Player?
		return if seat.userId then Players:GetPlayerByUserId(seat.userId) else nil
	end
	local missing = 0
	for _, seat in seats do
		if not seat.bot and not seated(seat) then
			missing += 1
		end
	end
	local standIns = BotIdentity.Make(missing, 5, STAND_IN_FIRST_ID)
	local list: { { player: Player?, bot: any?, team: number, party: number? } } = {}
	for _, seat in seats do
		local player = seated(seat)
		if player then
			table.insert(list, { player = player, team = seat.team, party = seat.party })
		elseif seat.bot then
			table.insert(list, { bot = seat.bot, team = seat.team })
		else
			table.insert(list, { bot = table.remove(standIns), team = seat.team })
		end
	end
	return list
end

local function practiceKind(): string?
	return if kind == "Solo" or kind == "Bot" or kind == "First" or kind == "Stage" then kind else nil
end

-- Waits for the players (up to ArriveSeconds), then a short beat with everyone shown as joined, then the round.
local function runWaitingRoom()
	-- Studio's pretend no-shows are waited for briefly; nobody is coming.
	local arriveSeconds = if ServerRole.CanTeleport() then GLOBAL.ArriveSeconds else StudioConfig.FakeArriveSeconds
	startsAt = workspace:GetServerTimeNow() + arriveSeconds
	local arriveBy = os.clock() + arriveSeconds
	local lastShown, lastSent = "", 0
	while os.clock() < arriveBy and not everyoneHere() do
		-- Sent on every change, and every so often anyway for a client whose controller started late.
		local shown = HttpService:JSONEncode(payload())
		if shown ~= lastShown or os.clock() - lastSent > RESEND_SECONDS then
			lastShown, lastSent = shown, os.clock()
			broadcast()
		end
		task.wait(TICK_SECONDS)
	end
	local dataBy = os.clock() + DATA_WAIT_SECONDS
	while os.clock() < dataBy and not dataReady() do
		task.wait(TICK_SECONDS)
	end
	phase = "Starting"
	startsAt = workspace:GetServerTimeNow() + GLOBAL.ReadySeconds
	broadcast()
	task.wait(GLOBAL.ReadySeconds)

	local RoundService = Loader.RoundService
	local practice = practiceKind()
	for _ = 1, 20 do
		local started, matchId = RoundService:StartMatch(mode, roundSeats() :: any, practice :: any, stage)
		if started then
			roundMatchId = matchId
			phase = "Playing"
			broadcast()
			log:Info("match server started its %s round", mode)
			return
		end
		task.wait(TICK_SECONDS)
	end
	log:Warn("the round would not start; sending everyone back")
	phase = "Leaving"
	broadcast()
	sendHome(Players:GetPlayers())
end

local function partyOf(player: Player): number?
	for _, seat in seats do
		if seat.userId == player.UserId then
			return seat.party
		end
	end
	return nil
end

-- Back to a lobby once the round is over. A party goes in one teleport (so it lands in one lobby) with its member
-- list, so the lobby can put it back together; its leader's Play Again decides for the whole party. Everyone else
-- goes in groups by their own Play Again request.
local function sendGroupsHome(players: { Player })
	local groups: { [string]: { players: { Player }, data: { [string]: any }? } } = {}
	local function join(key: string, player: Player, data: { [string]: any }?)
		local group = groups[key]
		if not group then
			group = { players = {}, data = data }
			groups[key] = group
		end
		table.insert(group.players, player)
	end
	local function againOf(player: Player?): { [string]: any }?
		local request = if player then Loader.MatchmakingService:AgainRequest(player) else nil
		return if request then { mode = request.mode, practice = request.practice, stage = request.stage } else nil
	end
	local parties: { [number]: { Player } } = {}
	for _, player in players do
		local leader = partyOf(player)
		if leader then
			parties[leader] = parties[leader] or {}
			table.insert(parties[leader], player)
		else
			local again = againOf(player)
			local key = if again then `{again.practice or ""}:{again.stage or ""}:{again.mode}` else ""
			join(key, player, if again then { again = again } else nil)
		end
	end
	for leader, members in parties do
		local ids = {}
		for _, member in members do
			table.insert(ids, member.UserId)
		end
		local data: { [string]: any } = { party = { leader = leader, members = ids } }
		data.again = againOf(Players:GetPlayerByUserId(leader))
		for _, member in members do
			join(`party:{leader}`, member, data)
		end
	end
	for _, group in groups do
		sendHome(group.players, group.data)
	end
end

local function sendEveryoneHome()
	phase = "Leaving"
	broadcast()
	sendGroupsHome(Players:GetPlayers())
end

-- Players done with the result screen go at once. Those passed together who came as a party travel as one (one
-- teleport lands them in one lobby); RematchService decides who goes with whom.
function MatchServerService:SendHome(players: { Player })
	sendGroupsHome(players)
end

-- Takes `player` out of their party here: they travel home alone, and the rest no longer wait on them.
function MatchServerService:SplitParty(player: Player)
	for _, seat in seats do
		if seat.userId == player.UserId then
			seat.party = nil
		end
	end
	player:SetAttribute(IN_PARTY_ATTRIBUTE, nil)
	player:SetAttribute(PARTY_LEADER_ATTRIBUTE, nil)
end

-- The round this server now plays: RematchService clears it while a rematch switches rounds, then hands over the new
-- one, so the switch is never read as the round being over.
function MatchServerService:SetRound(matchId: number?)
	roundMatchId = matchId
end

function MatchServerService:SendEveryoneHome()
	sendEveryoneHome()
end

-- One player home now, without waiting for their party: someone leaving a round still in play.
function MatchServerService:SendHomeNow(player: Player)
	sendHome({ player })
end

function MatchServerService:Init() end

-- The practice kind this match server was reserved for ("Solo", "Bot", "First"); nil for a real match.
function MatchServerService:Kind(): string?
	return kind
end

function MatchServerService:Start()
	ServerRole.Publish()
	if not ServerRole.IsMatchServer() then
		return
	end
	-- A trip home can fail after it has started: it must not strand the player here, whatever this server is doing
	-- (a rematch keeps it running). Anyone not back in a round is sent again, a little later each time.
	TeleportService.TeleportInitFailed:Connect(function(player: Player)
		sentHome[player] = nil
		local tries = (homeTries[player] or 0) + 1
		homeTries[player] = tries
		if tries == RETRY_HOME_WARN then
			Notify:FireClient(player, {
				text = "Couldn't reach a lobby - still trying. Rejoin if it takes long.",
				kind = "warn",
			})
		end
		task.delay(RETRY_HOME_SECONDS * math.min(tries, RETRY_HOME_WARN), function()
			if player.Parent and not sentHome[player] and Loader.RoundService:MatchOf(player) == nil then
				sendGroupsHome({ player })
			end
		end)
	end)
	task.spawn(function()
		local roster = loadRoster()
		if not roster then
			log:Warn("no roster for this match server; sending everyone back")
			phase = "Leaving"
			broadcast()
			sendHome(Players:GetPlayers())
			Players.PlayerAdded:Connect(function(player)
				sendHome({ player })
			end)
			return
		end
		mode = GameModes.Parse(roster.mode) or RoundConfig.DefaultMode
		kind = roster.kind
		stage = if type(roster.stage) == "string" then roster.stage else nil
		seats = seatsOf(roster)
		-- Only the roster knows who came as a party here; the leave prompt warns that leaving alone splits it.
		local function markParty(player: Player)
			local leader = partyOf(player)
			player:SetAttribute(IN_PARTY_ATTRIBUTE, if leader then true else nil)
			player:SetAttribute(PARTY_LEADER_ATTRIBUTE, leader)
		end
		for _, player in Players:GetPlayers() do
			markParty(player)
			noteArrival(player)
		end
		Players.PlayerAdded:Connect(function(player)
			if ServerRole.CanTeleport() and not inRoster(player) then
				sendHome({ player })
				return
			end
			markParty(player)
			noteArrival(player)
			MatchWaiting:FireClient(player, payload())
		end)
		runWaitingRoom()
	end)

	-- When the round closes everyone still here goes home; a rematch (RematchService) starts the next round instead.
	-- Leavers already went (SendHome, SendHomeNow).
	task.spawn(function()
		local sawRound = false
		while true do
			task.wait(TICK_SECONDS)
			local RoundService = Loader.RoundService
			if phase ~= "Playing" or not RoundService or not roundMatchId then
				continue
			end
			local current = RoundService:GetPhase(roundMatchId)
			if current ~= "Lobby" then
				sawRound = true
			end
			if sawRound and current == "Lobby" then
				sendEveryoneHome()
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		sentHome[player] = nil
		arrivedWith[player] = nil
		homeTries[player] = nil
	end)
end

return MatchServerService
