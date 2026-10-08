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
local BotConfig = require(ReplicatedStorage.Shared.Config.BotConfig)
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

type MatchBot = {
	userId: number,
	status: PlayerStatus,
}

local RoundService = {}

local log = Log.new("RoundService")
local phase: RoundConfig.Phase = "Lobby"
local phaseTimer: TimerKit.Timer = TimerKit.Start(0)
local matchId = 0
local mode: RoundConfig.ModeId = RoundConfig.DefaultMode
local matchPlayers: { [Player]: MatchPlayer } = {}
local lobbyCooldown: TimerKit.Timer? = nil
local practice = false
local bot: MatchBot? = nil

local function statusList(): { { userId: number, status: PlayerStatus, team: number } }
	local list: { { userId: number, status: PlayerStatus, team: number } } = {}
	for player, entry in matchPlayers do
		table.insert(list, { userId = player.UserId, status = entry.status, team = entry.team })
	end
	if bot then
		table.insert(list, { userId = bot.userId, status = bot.status, team = 0 })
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
	return countHumans(status) + (if bot and bot.status == status then 1 else 0)
end

-- The bot never fires TankDestroyed (listeners treat its victim as a Player), so its death is read off the arena.
local function syncBot()
	if not bot or bot.status ~= "Alive" then
		return
	end
	local tank = Loader.ArenaService:BotTank()
	if not tank or not tank.alive then
		bot.status = "Dead"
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

local function soleSurvivor(): Player?
	for player, entry in matchPlayers do
		if entry.status == "Alive" then
			return player
		end
	end
	return nil
end

local function aliveTeams(): { number }
	local seen: { [number]: boolean } = {}
	local teams = {}
	for _, entry in matchPlayers do
		if entry.status == "Alive" and not seen[entry.team] then
			seen[entry.team] = true
			table.insert(teams, entry.team)
		end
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

-- MatchmakingService hands players over already seated (parties together, the rest shuffled), so teams follow
-- that order rather than reshuffling it.
local function assignTeams(players: { Player }, teamSize: number): { [Player]: number }
	local teams = {}
	for index, player in players do
		teams[player] = math.min(2, (index - 1) // teamSize + 1)
	end
	return teams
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

function RoundService:GetTeam(player: Player): number
	local entry = matchPlayers[player]
	return if entry then entry.team else 0
end

function RoundService:AreTeammates(a: Player, b: Player): boolean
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

function RoundService:HasBot(): boolean
	return bot ~= nil
end

-- "Bot" for a practice duel, "Solo" for a training round, nil for a real match.
function RoundService:PracticeKind(): string?
	if bot then
		return "Bot"
	end
	return if practice then "Solo" else nil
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

function RoundService:StartRound(
	party: { Player },
	countdownSeconds: number?,
	startMode: RoundConfig.ModeId?,
	withBot: boolean?
): boolean
	if not self:CanStart() then
		return false
	end

	local nextMode = startMode or RoundConfig.DefaultMode
	local modeConfig = RoundConfig.Modes[nextMode]
	if withBot and modeConfig.teamSize > 0 then
		return false
	end

	local players = {}
	for _, player in party do
		if player.Parent then
			table.insert(players, player)
		end
	end
	local tankCount = #players + (if withBot then 1 else 0)
	local practiceRound = not withBot
		and #players == 1
		and nextMode == RoundConfig.DefaultMode
		and RoundConfig.Party.AllowSolo
	local minimum = if practiceRound then 1 else math.max(MIN_TANKS, modeConfig.minPlayers)
	if #players < 1 or tankCount < minimum or tankCount > modeConfig.maxPlayers then
		return false
	end
	practice = practiceRound

	local teams = if modeConfig.teamSize > 0 then assignTeams(players, modeConfig.teamSize) else nil
	matchId += 1
	if not Loader.ArenaService:Build(players, matchId, nextMode, teams, withBot) then
		log:Warn("arena failed to build; the round will not start")
		return false
	end

	mode = nextMode
	table.clear(matchPlayers)
	for _, player in players do
		matchPlayers[player] = { player = player, status = "Alive", team = if teams then teams[player] else 0 }
	end
	bot = if withBot then { userId = BotConfig.UserId, status = "Alive" } else nil

	Loader.MatchmakingService:SetOpen(false)
	setPhase("Countdown", math.max(0, countdownSeconds or RoundConfig.Phases.Countdown))
	return true
end

function RoundService:_cancelCountdown()
	table.clear(matchPlayers)
	bot = nil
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

function RoundService:EndRound(outcome: GameEvents.RoundOutcome, winner: Player?, winnerTeam: number?)
	if phase ~= "Active" then
		return
	end

	setPhase("Ending", RoundConfig.Phases.Ending)
	local winnerUserId = if winner then winner.UserId else nil
	-- A duel against the bot is practice: nobody is reported as the winner to rewards, quests or streaks,
	-- and the result screen still names who actually won.
	if bot then
		if outcome == "Won" and winner == nil and bot.status == "Alive" then
			winnerUserId = bot.userId
		end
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
	bot = nil
	Loader.ArenaService:Teardown()
	local cooldown = if GameConfig.Debug.AutoPlay
		then 0
		else Loader.StudioTestService:CapWait(RoundConfig.Phases.LobbyCooldown)
	lobbyCooldown = TimerKit.Start(cooldown)
	setPhase("Lobby", cooldown)
	Loader.MatchmakingService:SetOpen(true)
end

function RoundService:_tick()
	syncBot()
	if phase == "Countdown" then
		if
			countHumans("Alive") == 0
			or countStatus("Alive") < (if practice then 1 else MIN_TANKS)
			or (GameModes.IsTeams(mode) and #aliveTeams() < 2)
		then
			self:_cancelCountdown()
		elseif TimerKit.IsDone(phaseTimer) then
			self:_beginActive()
		end
		return
	end

	if phase == "Active" then
		local alive = countStatus("Alive")
		if GameModes.IsTeams(mode) then
			local teams = aliveTeams()
			if #teams >= 2 then
				return
			end
			if #teams == 1 then
				self:EndRound("Won", firstAliveOf(teams[1]), teams[1])
				return
			end
		elseif alive >= (if practice then 1 else 2) then
			return
		end
		if alive == 1 then
			self:EndRound("Won", soleSurvivor())
		elseif countStatus("Left") == 0 or countStatus("Dead") > 0 then
			self:EndRound("Draw", nil)
		else
			self:EndRound("Abandoned", nil)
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

	GameEvents.TankDestroyed:Connect(function(victim: Player)
		setStatus(victim, "Dead")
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
