--!strict
local TeleportService = game:GetService("TeleportService")
-- Runs a reserved match server: reads the roster a lobby filed for it, holds a waiting room while its players
-- arrive (bots appear to join one by one too), starts the round (bots take the seats of anyone who never came),
-- and sends everyone back to a lobby when it ends, carrying a Play Again request with them.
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
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local StudioConfig = require("@game/ReplicatedStorage/Shared/Config/Core/StudioConfig")

local MatchWaiting = Packet("MatchWaiting")
local RematchState = Packet("RematchState")
local MapVote = Packet("MapVote")

local GLOBAL = MatchmakingConfig.Global
local RETRY_HOME_SECONDS = 3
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
-- The one match this server plays, once it has started.
local roundMatchId: number? = nil
local seats: { Seat } = {}
local phase: Phase = "Waiting"
local startsAt = 0
local sentHome: { [Player]: boolean } = {}
-- Each player's Medals when their data loaded here, so the trip home can tell the lobby what they gained.
local arrivedWith: { [Player]: number } = {}
-- Players who chose LOBBY or PLAY AGAIN on the result screen (SendHome).
local chosen: { [Player]: boolean } = {}
-- PLAY AGAIN on this server: who is in for the rematch, their map votes, and when the first said so.
local rematch = {
	ready = {} :: { [Player]: boolean },
	votes = {} :: { [Player]: string },
	since = nil :: number?,
	-- Server time (for clients' countdowns) the ready-up ends at.
	readyEndsAt = 0,
	voting = false,
	voteEnds = 0,
	voteEndsAt = 0,
	starting = false,
}
local mapStyle: string? = nil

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
		local giveUp = os.clock() + DATA_WAIT_SECONDS
		while player.Parent and player:GetAttribute("DataLoaded") ~= true and os.clock() < giveUp do
			task.wait(0.5)
		end
		local medals = if player.Parent then tonumber(Loader.DataManager:GetValue(player, "Medals")) else nil
		if medals and arrivedWith[player] == nil then
			arrivedWith[player] = medals
		end
		log:Warn("%s arrived with %s medals", player.Name, tostring(medals))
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
		log:Warn("sending %s home: medals %s -> %s", player.Name, tostring(before), tostring(now))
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

-- The round's seats: the players who came (and, for a rematch, are `staying`), and a bot in everyone else's seat.
local function roundSeats(staying: ((Player) -> boolean)?): { { player: Player?, bot: any?, team: number } }
	local function seated(seat: Seat): Player?
		local player = if seat.userId then Players:GetPlayerByUserId(seat.userId) else nil
		return if player and (not staying or staying(player)) then player else nil
	end
	local missing = 0
	for _, seat in seats do
		if not seat.bot and not seated(seat) then
			missing += 1
		end
	end
	local standIns = BotIdentity.Make(missing, 5, STAND_IN_FIRST_ID)
	local list: { { player: Player?, bot: any?, team: number } } = {}
	for _, seat in seats do
		local player = seated(seat)
		if player then
			table.insert(list, { player = player, team = seat.team })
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

-- Players who chose LOBBY or PLAY AGAIN on the result screen go at once, rather than when the round closes. A party
-- only travels together (one teleport lands it in one lobby), so a member who chose waits for the rest of the party
-- here, and the round's close takes whoever never chose.
function MatchServerService:SendHome(players: { Player })
	-- A party leader leaving takes the party along, as their PLAY AGAIN would have.
	local followers: { Player } = {}
	for _, player in players do
		rematch.ready[player] = nil
		if partyOf(player) == player.UserId then
			for _, other in Players:GetPlayers() do
				if other ~= player and partyOf(other) == player.UserId and not table.find(players, other) then
					table.insert(followers, other)
				end
			end
		end
	end
	if #followers > 0 then
		Loader.RoundService:LeaveEnding(followers)
	end
	local ready: { Player } = {}
	local parties: { [number]: boolean } = {}
	for _, player in players do
		chosen[player] = true
		local leader = partyOf(player)
		if leader then
			parties[leader] = true
		else
			table.insert(ready, player)
		end
	end
	for leader in parties do
		local members: { Player } = {}
		local allChose = true
		for _, other in Players:GetPlayers() do
			if partyOf(other) == leader then
				table.insert(members, other)
				allChose = allChose and chosen[other] == true
			end
		end
		if allChose then
			table.move(members, 1, #members, #ready + 1, ready)
		end
	end
	sendGroupsHome(ready)
end

-- One player home now, without waiting for their party: someone leaving a round still in play.
function MatchServerService:SendHomeNow(player: Player)
	sendHome({ player })
end

local function humansHere(): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		if not sentHome[player] then
			table.insert(list, player)
		end
	end
	return list
end

local function validStyle(styleId: any): boolean
	for _, style in ArenaConfig.MapStyles do
		if style.id == styleId then
			return true
		end
	end
	return false
end

local function rosterHumans(): number
	local count = 0
	for _, seat in seats do
		count += if seat.userId then 1 else 0
	end
	return count
end

-- A VIP's terrain vote counts VipVoteWeight times: a small perk, since no ground favours anyone.
local function voteWeight(player: Player): number
	local perks = Loader.VipPerksService
	return if perks and perks:IsVip(player) then GLOBAL.VipVoteWeight else 1
end

local function pushRematch()
	local here = humansHere()
	local ready, counts, list = 0, {}, {}
	for _, player in here do
		local isReady = rematch.ready[player] == true
		ready += if isReady then 1 else 0
		table.insert(list, { userId = player.UserId, ready = isReady })
		local vote = rematch.votes[player]
		if vote then
			counts[vote] = (counts[vote] or 0) + voteWeight(player)
		end
	end
	local options = {}
	for _, style in ArenaConfig.MapStyles do
		table.insert(options, { id = style.id, name = style.name, blurb = style.blurb })
	end
	for _, player in here do
		RematchState:FireClient(player, {
			stage = if rematch.voting then "Vote" else "Ready",
			ready = ready,
			total = #here,
			mine = rematch.ready[player] == true,
			players = list,
			endsAt = if rematch.voting then rematch.voteEndsAt elseif rematch.since then rematch.readyEndsAt else nil,
			votes = counts,
			myVote = rematch.votes[player],
			myWeight = voteWeight(player),
			options = options,
		})
	end
end

-- Most votes wins; a tie is settled at random; no votes keeps the ground played on.
local function chosenStyle(): string?
	local counts: { [string]: number } = {}
	local best = 0
	for player, vote in rematch.votes do
		counts[vote] = (counts[vote] or 0) + voteWeight(player)
		best = math.max(best, counts[vote])
	end
	if best == 0 then
		return mapStyle
	end
	local tied = {}
	for styleId, count in counts do
		if count == best then
			table.insert(tied, styleId)
		end
	end
	table.sort(tied)
	return tied[math.random(1, #tied)]
end

local function resetRematch()
	table.clear(rematch.ready)
	table.clear(rematch.votes)
	rematch.since = nil
	rematch.voting = false
end

local function startRematch()
	rematch.starting = true
	local staying = table.clone(rematch.ready)
	local style = chosenStyle()
	resetRematch()
	local others = {}
	for _, player in humansHere() do
		if not staying[player] then
			table.insert(others, player)
		end
	end
	sendGroupsHome(others)
	local RoundService = Loader.RoundService
	if roundMatchId then
		RoundService:Close(roundMatchId)
	end
	local list = roundSeats(function(player)
		return staying[player] == true
	end)
	local started, matchId = RoundService:StartMatch(mode, list :: any, practiceKind() :: any, stage, style)
	rematch.starting = false
	if not started then
		log:Warn("the rematch would not start; sending everyone back")
		sendEveryoneHome()
		return
	end
	roundMatchId = matchId
	mapStyle = style
	log:Info("match server started a %s rematch on %s ground", mode, style or "default")
end

-- The ready-up is over: the players in for it vote on the ground and everyone else goes home. A real match that
-- only one of its players wants again goes back through the queue instead, to meet new players rather than bots.
local function beginVote()
	local staying = {}
	for player in rematch.ready do
		if player.Parent and not sentHome[player] then
			table.insert(staying, player)
		end
	end
	local minimum = GLOBAL.RematchMinPlayers
	if not practiceKind() and #staying < minimum and rosterHumans() >= minimum then
		resetRematch()
		for _, player in staying do
			Loader.MatchmakingService:QueueAgain(player)
		end
		return
	end
	local others = {}
	for _, player in humansHere() do
		if not rematch.ready[player] then
			table.insert(others, player)
		end
	end
	sendGroupsHome(others)
	rematch.voting = true
	rematch.voteEnds = os.clock() + GLOBAL.RematchVoteSeconds
	rematch.voteEndsAt = workspace:GetServerTimeNow() + GLOBAL.RematchVoteSeconds
	pushRematch()
end

-- PLAY AGAIN on a match server: stay for a rematch here instead of going back through a lobby. A party leader's
-- press counts for the whole party. False when this server has no ready-up running (or it is a first match, which
-- goes back to the lobby guide).
function MatchServerService:Rematch(player: Player): boolean
	local RoundService = Loader.RoundService
	if phase ~= "Playing" or kind == "First" or rematch.voting or RoundService:GetPhase(roundMatchId) ~= "Ending" then
		return false
	end
	if RoundService:MatchOf(player) == nil or sentHome[player] then
		return false
	end
	local leader = partyOf(player)
	-- A member waits for their leader, whose press readies the whole party; once the leader has gone, they choose alone.
	local leaderHere = leader and Players:GetPlayerByUserId(leader)
	if leader ~= player.UserId and leaderHere and not sentHome[leaderHere] then
		return true
	end
	for _, other in humansHere() do
		if other == player or (leader == player.UserId and partyOf(other) == leader) then
			rematch.ready[other] = true
		end
	end
	if not rematch.since then
		rematch.since = os.clock()
		rematch.readyEndsAt = workspace:GetServerTimeNow() + GLOBAL.RematchWaitSeconds
	end
	pushRematch()
	return true
end

local function readyDue(): boolean
	if not rematch.since or rematch.voting or rematch.starting then
		return false
	end
	if os.clock() - rematch.since >= GLOBAL.RematchWaitSeconds then
		return true
	end
	for _, player in humansHere() do
		if not rematch.ready[player] then
			return false
		end
	end
	return true
end

local function voteDue(): boolean
	if os.clock() >= rematch.voteEnds then
		return true
	end
	for player in rematch.ready do
		if player.Parent and not rematch.votes[player] then
			return false
		end
	end
	return true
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
	-- A trip home can fail after it has started: it must not strand the player on this server. Before the round
	-- closes, the close sends them again; after it, they are retried here.
	TeleportService.TeleportInitFailed:Connect(function(player: Player)
		sentHome[player] = nil
		if phase == "Leaving" then
			task.delay(RETRY_HOME_SECONDS, function()
				if player.Parent then
					sendGroupsHome({ player })
				end
			end)
		end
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

	MapVote.OnServerEvent:Connect(function(player: Player, data: any)
		local styleId = if type(data) == "table" then data.style else nil
		local RoundService = Loader.RoundService
		if not validStyle(styleId) or not rematch.voting or not rematch.ready[player] then
			return
		end
		if not RoundService or RoundService:GetPhase(roundMatchId) ~= "Ending" then
			return
		end
		rematch.votes[player] = styleId
		pushRematch()
	end)

	-- When the round is over everyone goes home, unless they stay for a rematch. Leavers already went (SendHomeNow).
	task.spawn(function()
		local sawRound = false
		local lastPhase = ""
		while true do
			task.wait(TICK_SECONDS)
			local RoundService = Loader.RoundService
			if phase ~= "Playing" or not RoundService or rematch.starting then
				continue
			end
			local current = RoundService:GetPhase(roundMatchId)
			if current == "Ending" and lastPhase ~= "Ending" and kind ~= "First" then
				pushRematch()
			end
			lastPhase = current
			if current == "Ending" and rematch.voting then
				if voteDue() then
					startRematch()
				end
				continue
			elseif current == "Ending" and readyDue() then
				beginVote()
				continue
			end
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
		chosen[player] = nil
		rematch.ready[player] = nil
		rematch.votes[player] = nil
	end)
end

return MatchServerService
