--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local GameModes = require(ReplicatedStorage.Shared.Util.GameModes)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)

local RoundState = Packet("RoundState")
local RequestRoundState = Packet("RequestRoundState")
local RoundResult = Packet("RoundResult")
local LeaveMatch = Packet("LeaveMatch")

local TICK_SECONDS = 0.25
local MIN_TANKS = 2

export type PlayerStatus = "Alive" | "Dead" | "Left"

type MatchPlayer = {
	player: Player,
	status: PlayerStatus,
	team: number,
}

-- Stands in for a bot wherever a Player would go in a gameplay event (the victim of TankDamaged/TankDestroyed).
export type BotProxy = { UserId: number, Name: string, DisplayName: string, IsBot: boolean }
export type Seat = { player: Player?, bot: any?, team: number }
-- "Solo" is a training round alone, "Bot" a practice duel against the training bot; nil is a real match, with or
-- without bots filling seats.
export type PracticeKind = "Solo" | "Bot"

type MatchBot = {
	proxy: BotProxy,
	status: PlayerStatus,
	team: number,
}

local RoundService = {}

local log = Log.new("RoundService")
local phase: RoundConfig.Phase = "Lobby"
local phaseTimer: TimerKit.Timer = TimerKit.Start(0)
local matchId = 0
local mode: RoundConfig.ModeId = RoundConfig.DefaultMode
local matchPlayers: { [Player]: MatchPlayer } = {}
local lobbyCooldown: TimerKit.Timer? = nil
local practiceKind: PracticeKind? = nil
local bots: { [number]: MatchBot } = {}

local function statusList(): { { userId: number, status: PlayerStatus, team: number } }
	local list: { { userId: number, status: PlayerStatus, team: number } } = {}
	for player, entry in matchPlayers do
		table.insert(list, { userId = player.UserId, status = entry.status, team = entry.team })
	end
	for userId, entry in bots do
		table.insert(list, { userId = userId, status = entry.status, team = entry.team })
	end
	return list
end

local function statePayload(): { [string]: any }
	return {
		phase = phase,
		startedAt = phaseTimer.startedAt,
		duration = phaseTimer.duration,
		matchId = matchId,
		mode = mode,
		players = statusList(),
	}
end

local function broadcastState()
	RoundState:Fire(statePayload())
end

local function setPhase(next: RoundConfig.Phase, duration: number)
	phase = next
	phaseTimer = TimerKit.Start(duration)
	broadcastState()
	log:Info("phase -> %s (%ds)", next, duration)
end

local function countHumans(status: PlayerStatus): number
	local n = 0
	for _, entry in matchPlayers do
		if entry.status == status then
			n += 1
		end
	end
	return n
end

local function countStatus(status: PlayerStatus): number
	local n = countHumans(status)
	for _, entry in bots do
		if entry.status == status then
			n += 1
		end
	end
	return n
end

-- Bot deaths are read off the arena as well as from TankDestroyed, so one can never be missed.
local function syncBots()
	local changed = false
	for userId, entry in bots do
		local tank = Loader.ArenaService:TankById(userId)
		if entry.status == "Alive" and (not tank or not tank.alive) then
			entry.status = "Dead"
			changed = true
		end
	end
	if changed then
		broadcastState()
	end
end

local function setStatus(player: Player, status: PlayerStatus)
	local entry = matchPlayers[player]
	if not entry or entry.status == status then
		return
	end
	entry.status = status
	broadcastState()
end

-- The last tank standing: a player, or else the user id of a bot.
local function soleSurvivor(): (Player?, number?)
	for player, entry in matchPlayers do
		if entry.status == "Alive" then
			return player, player.UserId
		end
	end
	for userId, entry in bots do
		if entry.status == "Alive" then
			return nil, userId
		end
	end
	return nil, nil
end

local function aliveTeams(): { number }
	local seen: { [number]: boolean } = {}
	local teams = {}
	local function note(entry: { status: PlayerStatus, team: number })
		if entry.status == "Alive" and not seen[entry.team] then
			seen[entry.team] = true
			table.insert(teams, entry.team)
		end
	end
	for _, entry in matchPlayers do
		note(entry)
	end
	for _, entry in bots do
		note(entry)
	end
	return teams
end

local function firstAliveOf(team: number): Player?
	for player, entry in matchPlayers do
		if entry.status == "Alive" and entry.team == team then
			return player
		end
	end
	return nil
end

function RoundService:GetPhase(): RoundConfig.Phase
	return phase
end

function RoundService:GetMatchId(): number
	return matchId
end

function RoundService:GetMode(): RoundConfig.ModeId
	return mode
end

-- `who` is a Player or a bot's stand-in.
function RoundService:GetTeam(who: any): number
	if typeof(who) == "Instance" then
		local entry = matchPlayers[who :: Player]
		return if entry then entry.team else 0
	end
	local entry = if type(who) == "table" then bots[who.UserId] else nil
	return if entry then entry.team else 0
end

function RoundService:AreTeammates(a: any, b: any): boolean
	local team = self:GetTeam(a)
	return team ~= 0 and team == self:GetTeam(b)
end

function RoundService:IsInRound(player: Player): boolean
	local entry = matchPlayers[player]
	return entry ~= nil and entry.status == "Alive" and (phase == "Countdown" or phase == "Active")
end

function RoundService:GetStatus(player: Player): PlayerStatus?
	local entry = matchPlayers[player]
	return if entry then entry.status else nil
end

-- "Bot" for a practice duel, "Solo" for a training round, nil for a real match.
function RoundService:PracticeKind(): PracticeKind?
	return practiceKind
end

-- The stand-in for the bot with `userId` in this round, for gameplay events; nil for anyone else. The practice
-- duel's training bot has none, so damage and kills on it earn nothing.
function RoundService:BotProxy(userId: number): BotProxy?
	local entry = bots[userId]
	return if entry and practiceKind ~= "Bot" then entry.proxy else nil
end

function RoundService:GetPlayers(): { Player }
	local list = {}
	for player in matchPlayers do
		table.insert(list, player)
	end
	return list
end

function RoundService:AliveCount(): number
	return countStatus("Alive")
end

function RoundService:SecondsRemaining(): number
	return TimerKit.Remaining(phaseTimer)
end

function RoundService:CanStart(): boolean
	if phase ~= "Lobby" then
		return false
	end
	if lobbyCooldown and not TimerKit.IsDone(lobbyCooldown) then
		return false
	end
	return true
end

-- Quitting and being dropped are the same shape: the player stops counting as alive and their
-- tank leaves the arena, so the rest of the round resolves without waiting on them.
function RoundService:Drop(player: Player): boolean
	local entry = matchPlayers[player]
	if not entry or entry.status ~= "Alive" then
		return false
	end
	if phase ~= "Countdown" and phase ~= "Active" then
		return false
	end
	setStatus(player, "Left")
	Loader.ArenaService:Remove(player)
	log:Info("%s left match %d", player.Name, matchId)
	return true
end

-- Starts a round with `seats` already seated (parties together, teams decided, bots filling the rest), so teams
-- follow them rather than being reshuffled. Players who left in the meantime are skipped.
function RoundService:StartMatch(startMode: RoundConfig.ModeId, seats: { Seat }, kind: PracticeKind?): boolean
	if not self:CanStart() then
		return false
	end
	local modeConfig = RoundConfig.Modes[startMode]
	local kept: { Seat } = {}
	local humans = 0
	for _, seat in seats do
		local player = seat.player
		if seat.bot or (player and player.Parent) then
			table.insert(kept, seat)
			humans += if player then 1 else 0
		end
	end
	local minimum = if kind == "Solo" then 1 else MIN_TANKS
	if humans < 1 or #kept < minimum or #kept > modeConfig.maxPlayers then
		return false
	end

	matchId += 1
	if not Loader.ArenaService:Build(kept :: any, matchId, startMode) then
		log:Warn("arena failed to build; the round will not start")
		return false
	end

	mode = startMode
	practiceKind = kind
	table.clear(matchPlayers)
	table.clear(bots)
	for _, seat in kept do
		local player, bot = seat.player, seat.bot
		if player then
			matchPlayers[player] = { player = player, status = "Alive", team = seat.team }
		elseif bot then
			bots[bot.userId] = {
				proxy = { UserId = bot.userId, Name = bot.name, DisplayName = bot.displayName, IsBot = true },
				status = "Alive",
				team = seat.team,
			}
		end
	end

	Loader.MatchmakingService:SetOpen(false)
	setPhase("Countdown", RoundConfig.Phases.Countdown)
	return true
end

function RoundService:_cancelCountdown()
	table.clear(matchPlayers)
	table.clear(bots)
	Loader.ArenaService:Teardown()
	lobbyCooldown = TimerKit.Start(0)
	setPhase("Lobby", 0)
	Loader.MatchmakingService:SetOpen(true)
	log:Info("match %d cancelled: too few players left during the countdown", matchId)
end

function RoundService:_beginActive()
	setPhase("Active", 0)
	for player in matchPlayers do
		GameEvents.PlayerJoinedRound:Fire(player, matchId)
	end
	GameEvents.RoundStarted:Fire(matchId, self:GetPlayers())
end

type Verdict = { outcome: GameEvents.RoundOutcome, winner: Player?, winnerTeam: number?, winnerId: number? }

-- How an Active round stands once nobody is left to beat: nil while it plays on.
local function verdict(): Verdict?
	if GameModes.IsTeams(mode) then
		local teams = aliveTeams()
		if #teams >= 2 then
			return nil
		end
		if #teams == 1 then
			return { outcome = "Won", winner = firstAliveOf(teams[1]), winnerTeam = teams[1] }
		end
	elseif countStatus("Alive") >= (if practiceKind == "Solo" then 1 else 2) then
		return nil
	end
	if countStatus("Alive") == 1 then
		local survivor, survivorId = soleSurvivor()
		return { outcome = "Won", winner = survivor, winnerId = survivorId }
	elseif countStatus("Left") == 0 or countStatus("Dead") > 0 then
		return { outcome = "Draw" }
	end
	return { outcome = "Abandoned" }
end

-- True once the Active round has a result, so the shot that settled it can play out before it ends.
function RoundService:IsDecided(): boolean
	return phase == "Active" and verdict() ~= nil
end

-- `winnerId` names a bot that won (bots are not Players, so `winner` is nil for them).
function RoundService:EndRound(
	outcome: GameEvents.RoundOutcome,
	winner: Player?,
	winnerTeam: number?,
	winnerId: number?
)
	if phase ~= "Active" then
		return
	end

	setPhase("Ending", RoundConfig.Phases.Ending)
	local winnerUserId = if winner then winner.UserId else winnerId
	-- A practice duel against the training bot reports nobody as the winner to rewards, quests or streaks; the
	-- result screen still names who actually won. Bots filling a real match change nothing: it counts in full.
	if practiceKind == "Bot" then
		winner = nil
	end
	for player, entry in matchPlayers do
		if player.Parent then
			local teamWon = if GameModes.IsTeams(mode)
				then winnerTeam ~= nil and entry.team == winnerTeam and entry.status ~= "Left"
				else nil
			local payout = Loader.RewardService:Settle(player, outcome, winner, teamWon)
			RoundResult:FireClient(player, {
				outcome = outcome,
				status = entry.status,
				mode = mode,
				winnerTeam = winnerTeam,
				team = entry.team,
				winnerUserId = winnerUserId,
				matchId = matchId,
				currency = payout.currency,
				xp = payout.xp,
				damage = payout.damage,
				kills = payout.kills,
				accountXp = payout.accountXp,
				totalXp = tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0,
			})
		end
	end

	GameEvents.RoundEnded:Fire(matchId, outcome, winner)
	if GameModes.IsTeams(mode) then
		GameEvents.TeamRoundEnded:Fire(matchId, winnerTeam)
	end
	log:Info("match %d ended: %s", matchId, outcome)
end

function RoundService:_returnToLobby()
	table.clear(matchPlayers)
	table.clear(bots)
	Loader.ArenaService:Teardown()
	local cooldown = if GameConfig.Debug.AutoPlay
		then 0
		else Loader.StudioTestService:CapWait(RoundConfig.Phases.LobbyCooldown)
	lobbyCooldown = TimerKit.Start(cooldown)
	setPhase("Lobby", cooldown)
	Loader.MatchmakingService:SetOpen(true)
end

function RoundService:_tick()
	syncBots()
	if phase == "Countdown" then
		if
			countHumans("Alive") == 0
			or countStatus("Alive") < (if practiceKind == "Solo" then 1 else MIN_TANKS)
			or (GameModes.IsTeams(mode) and #aliveTeams() < 2)
		then
			self:_cancelCountdown()
		elseif TimerKit.IsDone(phaseTimer) then
			self:_beginActive()
		end
		return
	end

	if phase == "Active" then
		-- Once every player has left, nobody is watching the bots play on.
		if countHumans("Alive") == 0 and countHumans("Dead") == 0 then
			RoundService:EndRound("Abandoned", nil)
			return
		end
		-- The shot that settles the round plays out (its blasts and the death explosion) before the round ends.
		local turns = Loader.TurnService
		if turns and turns:IsResolving() then
			return
		end
		local result = verdict()
		if result then
			RoundService:EndRound(result.outcome, result.winner, result.winnerTeam, result.winnerId)
		end
		return
	end

	if phase == "Ending" and TimerKit.IsDone(phaseTimer) then
		self:_returnToLobby()
	end
end

function RoundService:Init() end

function RoundService:Start()
	PacketGuard.connect(RequestRoundState, "RequestRoundState", 1, function(player)
		RoundState:FireClient(player, statePayload())
	end)

	LeaveMatch.OnServerEvent:Connect(function(player)
		self:Drop(player)
	end)

	GameEvents.TankDestroyed:Connect(function(victim: any)
		if typeof(victim) == "Instance" then
			setStatus(victim :: Player, "Dead")
			return
		end
		local entry = if type(victim) == "table" then bots[victim.UserId] else nil
		if entry and entry.status ~= "Dead" then
			entry.status = "Dead"
			broadcastState()
		end
	end)

	-- A player who disconnects must stop counting as alive, or a round whose last living
	-- opponent disconnects never resolves.
	Players.PlayerRemoving:Connect(function(player)
		if matchPlayers[player] then
			self:Drop(player)
			if phase == "Lobby" or phase == "Ending" then
				matchPlayers[player] = nil
			end
		end
	end)

	lobbyCooldown = TimerKit.Start(0)
	setPhase("Lobby", 0)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			local ok, err = pcall(function()
				self:_tick()
			end)
			if not ok then
				log:Error("tick failed: %s", tostring(err))
			end
		end
	end)
end

return RoundService
