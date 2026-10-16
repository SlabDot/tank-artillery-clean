--!strict
-- PLAY AGAIN on a result screen, the same on a lobby (local matches) and on a match server: everyone still on it
-- chooses PLAY AGAIN or LOBBY, each with their own time from when their buttons showed; the players staying vote on
-- the ground; then the rematch starts in place, in the same seats, with bots for whoever went. A party's leader
-- chooses for the party; a member may still leave alone. A real match that too few of its players want again sends
-- the ones who do back through the queue to meet new players.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local BotIdentity = require("@game/ReplicatedStorage/Shared/Util/Match/BotIdentity")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local RematchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RematchConfig")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")

local RematchState = Packet("RematchState")
local RematchSeen = Packet("RematchSeen")
local MapVote = Packet("MapVote")
local Notify = Packet("Notify")

local TICK_SECONDS = 0.25
local VOTE_GAP_SECONDS = 0.25
-- StartMatch gives every bot a fresh id; these only keep the stand-ins apart until then.
local STAND_IN_FIRST_ID = -300
local STAND_IN_LEVEL = 5

type Choice = "Again" | "Lobby" | "Gone"
type Outcome = "Rematch" | "Lobby" | "Queue"
type Step = "Choose" | "Vote" | "Go"

type Entry = {
	player: Player,
	name: string,
	-- The party leader's user id, while the party holds together here.
	party: number?,
	choice: Choice?,
	-- The leader whose PLAY AGAIN readied this player.
	via: number?,
	-- When this player's buttons showed (os.clock).
	seenAt: number?,
	vote: string?,
	vip: boolean,
	-- What happens to them, once settled; `away` once they have gone.
	outcome: Outcome?,
	away: boolean,
}

type Session = {
	matchId: number,
	mode: RoundConfig.ModeId,
	practice: string?,
	stageId: string?,
	mapStyle: string?,
	seats: { any },
	-- Players dealt into the match, leavers included: a real match needs MinPlayers of them to rematch in place.
	humans: number,
	entries: { [Player]: Entry },
	order: { Player },
	openedAt: number,
	step: Step,
	voteEnds: number,
	goAt: number,
	shownDeadline: number?,
	pushQueued: boolean,
}

local RematchService = {}

local log = Log.new("RematchService")
local sessions: { [number]: Session } = {}
local sessionOf: { [Player]: Session } = {}

local function isVip(player: Player): boolean
	local perks = Loader.VipPerksService
	return perks ~= nil and perks:IsVip(player)
end

local function active(entry: Entry): boolean
	return entry.choice ~= "Lobby" and entry.choice ~= "Gone" and entry.outcome ~= "Lobby" and entry.player.Parent ~= nil
end

local function entryOf(session: Session, userId: number): Entry?
	for player, entry in session.entries do
		if player.UserId == userId then
			return entry
		end
	end
	return nil
end

local function isLeader(entry: Entry): boolean
	return entry.party == entry.player.UserId
end

-- The leader who decides for `entry`: only while they are still here and choosing.
local function leaderOf(session: Session, entry: Entry): Entry?
	if not entry.party or isLeader(entry) then
		return nil
	end
	local leader = entryOf(session, entry.party)
	return if leader and active(leader) then leader else nil
end

local function membersOf(session: Session, leader: Entry): { Entry }
	local list = {}
	for _, player in session.order do
		local entry = session.entries[player]
		if entry ~= leader and entry.party == leader.player.UserId then
			table.insert(list, entry)
		end
	end
	return list
end

-- Takes a player out of their party for the rest of this session; on a match server they also travel home alone.
local function split(entry: Entry)
	entry.party = nil
	entry.via = nil
	if ServerRole.IsMatchServer() then
		Loader.MatchServerService:SplitParty(entry.player)
	end
end

local function staying(session: Session): { Entry }
	local list = {}
	for _, player in session.order do
		local entry = session.entries[player]
		if entry.choice == "Again" and active(entry) then
			table.insert(list, entry)
		end
	end
	return list
end

-- A real match that had several players rematches in place only if enough of them stay.
local function needsPlayers(session: Session): boolean
	return session.practice == nil and session.humans >= RematchConfig.MinPlayers
end

local function tooFew(session: Session, count: number): boolean
	return needsPlayers(session) and count < RematchConfig.MinPlayers
end

local function votes(session: Session): boolean
	local rule = RematchConfig.Vote
	if session.practice == nil then
		return rule.Real
	end
	return if session.practice == "Custom" then rule.Custom else rule.Practice
end

local function deadlineOf(session: Session, entry: Entry): number
	local seen = entry.seenAt or session.openedAt + RematchConfig.SeenFallbackSeconds
	return seen + RematchConfig.ChoiceSeconds
end

local function undecided(session: Session): { Entry }
	local list = {}
	for _, player in session.order do
		local entry = session.entries[player]
		if entry.choice == nil and active(entry) then
			table.insert(list, entry)
		end
	end
	return list
end

-- When choosing ends (os.clock), once every undecided player's buttons have shown; nil while that is still unknown.
local function chooseDeadline(session: Session): number?
	local latest: number? = nil
	local fallbackPassed = os.clock() >= session.openedAt + RematchConfig.SeenFallbackSeconds
	for _, entry in undecided(session) do
		if not entry.seenAt and not fallbackPassed then
			return nil
		end
		local deadline = deadlineOf(session, entry)
		latest = if latest then math.max(latest, deadline) else deadline
	end
	return latest
end

local function serverTime(clock: number?): number?
	return if clock then Workspace:GetServerTimeNow() + (clock - os.clock()) else nil
end

local function voteCounts(session: Session): { [string]: number }
	local counts: { [string]: number } = {}
	for _, entry in staying(session) do
		if entry.vote then
			counts[entry.vote] = (counts[entry.vote] or 0) + 1
		end
	end
	return counts
end

-- Most votes wins. A tie goes to a ground a VIP voted for, else is settled at random; no votes keeps the ground.
local function chosenStyle(session: Session): string?
	local counts = voteCounts(session)
	local best = 0
	for _, count in counts do
		best = math.max(best, count)
	end
	if best == 0 then
		return session.mapStyle
	end
	local tied, vipPicks = {}, {}
	for styleId, count in counts do
		if count == best then
			table.insert(tied, styleId)
		end
	end
	for _, entry in staying(session) do
		if entry.vip and entry.vote and counts[entry.vote] == best and not table.find(vipPicks, entry.vote) then
			table.insert(vipPicks, entry.vote)
		end
	end
	local pool = if #vipPicks > 0 then vipPicks else tied
	table.sort(pool)
	return pool[math.random(1, #pool)]
end

local function styleOptions(): { { id: string, name: string, blurb: string? } }
	local options = {}
	for _, style in ArenaConfig.MapStyles do
		table.insert(options, { id = style.id, name = style.name, blurb = style.blurb })
	end
	return options
end

local function validStyle(styleId: any): boolean
	for _, style in ArenaConfig.MapStyles do
		if style.id == styleId then
			return true
		end
	end
	return false
end

-- The leader a player's chip is grouped under: only while both are still in it.
local function shownParty(session: Session, entry: Entry): number?
	if not entry.party or not active(entry) then
		return nil
	end
	local leader = entryOf(session, entry.party)
	return if leader and active(leader) then entry.party else nil
end

local function stateFor(session: Session, viewer: Player): { [string]: any }
	local mine = session.entries[viewer]
	local list = {}
	local again, total = 0, 0
	for _, player in session.order do
		local entry = session.entries[player]
		if active(entry) then
			total += 1
			again += if entry.choice == "Again" then 1 else 0
		end
		table.insert(list, {
			userId = player.UserId,
			name = entry.name,
			choice = if entry.outcome == "Lobby" then "Lobby" else entry.choice,
			leader = shownParty(session, entry),
			vote = if session.step == "Vote" then entry.vote else nil,
			vip = if entry.vip then true else nil,
		})
	end
	local leader = leaderOf(session, mine)
	local waiting = leader ~= nil and leader.choice == nil and mine.choice == nil
	local state: { [string]: any } = {
		matchId = session.matchId,
		stage = if mine.outcome then "Go" else session.step,
		players = list,
		again = again,
		total = total,
		need = if needsPlayers(session) then RematchConfig.MinPlayers else nil,
		bots = math.max(0, #session.seats - total),
		mine = mine.choice,
		canChoose = session.step == "Choose" and mine.choice == nil and not waiting and mine.outcome == nil,
		waitingFor = if waiting and leader then leader.player.UserId else nil,
		go = mine.outcome,
	}
	if session.step == "Choose" then
		state.endsAt = serverTime(chooseDeadline(session))
		state.duration = RematchConfig.ChoiceSeconds
	elseif session.step == "Vote" then
		state.endsAt = serverTime(session.voteEnds)
		state.duration = RematchConfig.VoteSeconds
		state.options = styleOptions()
		state.votes = voteCounts(session)
		state.myVote = mine.vote
	end
	return state
end

-- Everyone still on the result screen gets the session as they see it; several changes in one frame send once.
local function push(session: Session)
	if session.pushQueued then
		return
	end
	session.pushQueued = true
	task.defer(function()
		session.pushQueued = false
		for _, player in session.order do
			local entry = session.entries[player]
			if player.Parent and not entry.away then
				RematchState:FireClient(player, stateFor(session, player))
			end
		end
	end)
end

local function release(session: Session, entry: Entry)
	entry.away = true
	if sessionOf[entry.player] == session then
		sessionOf[entry.player] = nil
	end
end

local function finish(session: Session)
	if sessions[session.matchId] == session then
		sessions[session.matchId] = nil
	end
	for _, entry in session.entries do
		if not entry.outcome or entry.outcome == "Rematch" then
			release(session, entry)
		end
	end
end

-- Settled players who are not staying: their doors shut first (they are told where they are going), then they go.
local function sendOff(session: Session, list: { Entry }, outcome: Outcome)
	if #list == 0 then
		return
	end
	for _, entry in list do
		entry.outcome = outcome
		entry.vote = nil
	end
	push(session)
	task.delay(RematchConfig.GoSeconds, function()
		local RoundService = Loader.RoundService
		local leaving: { Player } = {}
		for _, entry in list do
			local player = entry.player
			release(session, entry)
			if not player.Parent then
				continue
			end
			if outcome == "Queue" then
				if Loader.MatchmakingService:QueueAgain(player, true) then
					Notify:FireClient(player, { text = "Nobody else stayed - finding new players", kind = "info" })
					continue
				end
			end
			table.insert(leaving, player)
		end
		RoundService:LeaveEnding(leaving)
	end)
end

local function averageLevel(list: { Entry }): number
	local total, count = 0, 0
	for _, entry in list do
		local xp = tonumber(Loader.DataManager:GetValue(entry.player, "Xp"))
		if xp then
			total += (PlayerLevel.FromXp(xp))
			count += 1
		end
	end
	return if count > 0 then math.floor(total / count + 0.5) else STAND_IN_LEVEL
end

-- The rematch's seats, in the order they were dealt: the players staying where they sat, the bots back in theirs,
-- and a stand-in bot in the seat of everyone who went. Nil when there are too few to play.
local function seatsFor(session: Session, list: { Entry }): { any }?
	local players: { Player } = {}
	local stays: { [Player]: Entry } = {}
	for _, entry in list do
		table.insert(players, entry.player)
		stays[entry.player] = entry
	end
	if session.practice == "Custom" then
		return Loader.RoomService:RematchSeats(session.matchId, players)
	end
	local missing = 0
	for _, seat in session.seats do
		if seat.player and not stays[seat.player] then
			missing += 1
		end
	end
	local standIns = BotIdentity.Make(missing, averageLevel(list), STAND_IN_FIRST_ID)
	local seats: { any } = {}
	for _, seat in session.seats do
		local entry = if seat.player then stays[seat.player] else nil
		if entry then
			local leader = entry.party and entryOf(session, entry.party)
			local together = leader ~= nil and stays[leader.player] ~= nil
			table.insert(seats, { player = entry.player, team = seat.team, party = if together then entry.party else nil })
		elseif seat.player then
			table.insert(seats, { bot = table.remove(standIns), team = seat.team })
		else
			table.insert(seats, { bot = seat.bot, team = seat.team })
		end
	end
	return seats
end

local function start(session: Session)
	local list = staying(session)
	finish(session)
	if #list == 0 then
		return
	end
	local RoundService = Loader.RoundService
	local seats = seatsFor(session, list)
	if not seats then
		for _, entry in list do
			Notify:FireClient(entry.player, { text = "Not enough players left to play again", kind = "info" })
		end
		sendOff(session, list, if session.practice == nil then "Queue" else "Lobby")
		return
	end
	local matchServer = ServerRole.IsMatchServer()
	if matchServer then
		Loader.MatchServerService:SetRound(nil)
	end
	local style = chosenStyle(session)
	RoundService:Close(session.matchId)
	local started, nextId = RoundService:StartMatch(session.mode, seats, session.practice :: any, session.stageId, style)
	if started and nextId then
		if session.practice == "Custom" then
			Loader.RoomService:Adopt(session.matchId, nextId)
		end
		if matchServer then
			Loader.MatchServerService:SetRound(nextId)
		end
		log:Info("match %d played again as %d with %d player(s) on %s", session.matchId, nextId, #list, style or "default")
		return
	end
	log:Warn("the rematch of match %d would not start", session.matchId)
	for _, entry in list do
		if entry.player.Parent then
			Notify:FireClient(entry.player, { text = "Couldn't start the rematch", kind = "warn" })
		end
	end
	if matchServer then
		Loader.MatchServerService:SendEveryoneHome()
	end
end

local function go(session: Session)
	session.step = "Go"
	session.goAt = os.clock() + RematchConfig.GoSeconds
	for _, entry in staying(session) do
		entry.outcome = "Rematch"
	end
	push(session)
end

-- With nobody left to vote, or too few to rematch, what is left of the session settles here.
local function settleStayers(session: Session): boolean
	local list = staying(session)
	if #list == 0 then
		finish(session)
		return true
	end
	if tooFew(session, #list) then
		sendOff(session, list, "Queue")
		finish(session)
		return true
	end
	return false
end

-- Choosing is over: whoever never chose goes to the lobby, then the players staying vote or go straight in.
local function settle(session: Session)
	sendOff(session, undecided(session), "Lobby")
	if settleStayers(session) then
		return
	end
	if votes(session) then
		session.step = "Vote"
		session.voteEnds = os.clock() + RematchConfig.VoteSeconds
		push(session)
	else
		go(session)
	end
end

local function allVoted(list: { Entry }): boolean
	for _, entry in list do
		if not entry.vote then
			return false
		end
	end
	return true
end

local function check(session: Session)
	if sessions[session.matchId] ~= session then
		return
	end
	local now = os.clock()
	if session.step == "Choose" then
		local deadline = chooseDeadline(session)
		if deadline ~= session.shownDeadline then
			session.shownDeadline = deadline
			push(session)
		end
		for _, entry in undecided(session) do
			if now < deadlineOf(session, entry) then
				return
			end
		end
		settle(session)
	elseif session.step == "Vote" then
		if settleStayers(session) then
			return
		end
		if now >= session.voteEnds or allVoted(staying(session)) then
			go(session)
		end
	elseif now >= session.goAt then
		start(session)
	end
end

local function changed(session: Session)
	push(session)
	check(session)
end

local function open(matchId: number)
	local RoundService = Loader.RoundService
	local match = RoundService:Get(matchId)
	if not match or match.practice == "First" or RoundService:IsTestRange(matchId) then
		return
	end
	local seats = RoundService:Roster(matchId)
	local session: Session = {
		matchId = matchId,
		mode = match.mode,
		practice = match.practice,
		stageId = match.stage,
		mapStyle = match.mapStyle,
		seats = seats,
		humans = 0,
		entries = {},
		order = {},
		openedAt = os.clock(),
		step = "Choose",
		voteEnds = 0,
		goAt = 0,
		shownDeadline = nil,
		pushQueued = false,
	}
	for _, seat in seats do
		local player = seat.player
		if not player then
			continue
		end
		session.humans += 1
		if player.Parent and RoundService:MatchOf(player) == match then
			session.entries[player] = {
				player = player,
				name = player.DisplayName,
				party = seat.party,
				vip = isVip(player),
				away = false,
			}
			table.insert(session.order, player)
			sessionOf[player] = session
		end
	end
	if #session.order == 0 then
		return
	end
	sessions[matchId] = session
	push(session)
end

local function chooseAgain(session: Session, entry: Entry)
	if session.step ~= "Choose" or entry.choice ~= nil or entry.outcome then
		push(session)
		return
	end
	local leader = leaderOf(session, entry)
	if leader and leader.choice == nil then
		push(session)
		return
	end
	entry.choice = "Again"
	GameEvents.PlayAgainPressed:Fire(entry.player)
	if isLeader(entry) then
		for _, member in membersOf(session, entry) do
			if member.choice == nil and active(member) then
				member.choice = "Again"
				member.via = entry.player.UserId
				GameEvents.PlayAgainPressed:Fire(member.player)
			end
		end
	end
	changed(session)
end

-- LOBBY is final. A leader takes along the members who left it to them; a member leaves alone.
local function chooseLobby(session: Session, entry: Entry)
	if session.step == "Go" or entry.outcome then
		return
	end
	local leaving = { entry }
	if isLeader(entry) then
		for _, member in membersOf(session, entry) do
			if not active(member) then
				continue
			end
			if member.choice == nil or member.via == entry.player.UserId then
				table.insert(leaving, member)
			else
				split(member)
			end
		end
	elseif entry.party then
		split(entry)
	end
	local players: { Player } = {}
	for _, leaver in leaving do
		leaver.choice = "Lobby"
		leaver.vote = nil
		release(session, leaver)
		table.insert(players, leaver.player)
	end
	Loader.RoundService:LeaveEnding(players)
	changed(session)
end

-- PLAY AGAIN ("Again") or LOBBY ("Lobby") from a result screen. False when `player` has no session (the first
-- match, or no result screen), so the caller handles it the old way.
function RematchService:Choose(player: Player, choice: "Again" | "Lobby"): boolean
	local session = sessionOf[player]
	local entry = session and session.entries[player]
	if not session or not entry then
		return false
	end
	if choice == "Again" then
		chooseAgain(session, entry)
	else
		chooseLobby(session, entry)
	end
	return true
end

-- True while match `matchId`'s rematch is switching in: its result screen must not close under it.
function RematchService:IsStarting(matchId: number): boolean
	local session = sessions[matchId]
	return session ~= nil and session.step == "Go"
end

function RematchService:Init()
	local budget = RematchConfig.SeenFallbackSeconds
		+ RematchConfig.ChoiceSeconds
		+ RematchConfig.VoteSeconds
		+ RematchConfig.GoSeconds
	if budget >= RoundConfig.Phases.Ending + RoundConfig.Phases.EndingChoice then
		log:Warn("choosing and voting (%ds) can outlast the result screen; raise RoundConfig EndingChoice", budget)
	end
end

function RematchService:Start()
	GameEvents.RoundEnded:Connect(function(matchId: number)
		open(matchId)
	end)
	GameEvents.MatchClosed:Connect(function(matchId: number)
		local session = sessions[matchId]
		if session then
			finish(session)
		end
	end)

	PacketGuard.connect(RematchSeen, "RematchSeen", 0.5, function(player: Player, data: any)
		local session = sessionOf[player]
		local entry = session and session.entries[player]
		if not session or not entry then
			return
		end
		local matchId = if type(data) == "table" then data.matchId else nil
		if matchId ~= nil and matchId ~= session.matchId then
			return
		end
		if not entry.seenAt then
			entry.seenAt = math.clamp(os.clock(), session.openedAt, session.openedAt + RematchConfig.SeenFallbackSeconds)
		end
		changed(session)
	end)

	MapVote.OnServerEvent:Connect(function(player: Player, data: any)
		if not PacketGuard.allow(player, "MapVote", VOTE_GAP_SECONDS) then
			return
		end
		local session = sessionOf[player]
		local entry = session and session.entries[player]
		local styleId = if type(data) == "table" then data.style else nil
		if not session or not entry or session.step ~= "Vote" or entry.choice ~= "Again" or not validStyle(styleId) then
			return
		end
		entry.vote = styleId
		changed(session)
	end)

	Players.PlayerRemoving:Connect(function(player)
		local session = sessionOf[player]
		local entry = session and session.entries[player]
		sessionOf[player] = nil
		if not session or not entry then
			return
		end
		entry.vote = nil
		entry.away = true
		if entry.choice ~= "Lobby" then
			entry.choice = "Gone"
		end
		if isLeader(entry) then
			for _, member in membersOf(session, entry) do
				if active(member) then
					split(member)
				end
			end
		end
		changed(session)
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			for _, session in table.clone(sessions) do
				local ok, err = pcall(function()
					check(session)
				end)
				if not ok then
					log:Error("match %d's play-again session failed: %s", session.matchId, tostring(err))
					finish(session)
				end
			end
		end
	end)
end

return RematchService
