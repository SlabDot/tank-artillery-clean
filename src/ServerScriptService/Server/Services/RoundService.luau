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
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)

local RoundState = Packet("RoundState")
local RequestRoundState = Packet("RequestRoundState")
local RoundResult = Packet("RoundResult")
local LeaveMatch = Packet("LeaveMatch")

local TICK_SECONDS = 0.25
local SPAWN_LIFT = 3
local STREAM_TIMEOUT = 5
local LOBBY_READY_ATTRIBUTE = "LobbyReady"
local DEFAULT_DIFFICULTY =
	RoundConfig.Difficulty.Tiers[RoundConfig.Difficulty.Default] :: RoundConfig.Difficulty

export type PlayerStatus = "Alive" | "Escaped" | "Caught" | "Left"

type MatchPlayer = {
	player: Player,
	status: PlayerStatus,
	joinedAt: number,
	seat: number,
}

local RoundService = {}

local log = Log.new("RoundService")
local phase: RoundConfig.Phase = "Lobby"
local phaseTimer: TimerKit.Timer = TimerKit.Start(0)
local matchId = 0
local matchPlayers: { [Player]: MatchPlayer } = {}
local lobbyCooldown: TimerKit.Timer? = nil
local difficulty: RoundConfig.DifficultyId = RoundConfig.Difficulty.Default

local function statusList(): { { userId: number, status: PlayerStatus } }
	local list: { { userId: number, status: PlayerStatus } } = {}
	for player, entry in matchPlayers do
		table.insert(list, { userId = player.UserId, status = entry.status })
	end
	return list
end

local function broadcastState()
	RoundState:Fire({
		phase = phase,
		startedAt = phaseTimer.startedAt,
		duration = phaseTimer.duration,
		matchId = matchId,
		players = statusList(),
	})
end

local function setPhase(next: RoundConfig.Phase, duration: number)
	phase = next
	phaseTimer = TimerKit.Start(duration)
	broadcastState()
	log:Info("phase -> %s (%ds)", next, duration)
end

local function livingCount(): number
	local n = 0
	for _, entry in matchPlayers do
		if entry.status == "Alive" then
			n += 1
		end
	end
	return n
end

local function countStatus(status: PlayerStatus): number
	local n = 0
	for _, entry in matchPlayers do
		if entry.status == status then
			n += 1
		end
	end
	return n
end

local function seatAt(player: Player, target: CFrame)
	local character = player.Character
	if not character or not character.PrimaryPart then
		return
	end

	local lifted = target + Vector3.new(0, SPAWN_LIFT, 0)
	-- The house is thousands of studs from the lobby, so it is not streamed in for this client
	-- yet; without this the character can land before the floor under it exists and fall through.
	local ok = pcall(function()
		player:RequestStreamAroundAsync(lifted.Position, STREAM_TIMEOUT)
	end)
	if not ok then
		log:Debug("stream-around for %s timed out; seating anyway", player.Name)
	end

	if not player.Character or player.Character ~= character or not character.Parent then
		return
	end
	character:PivotTo(lifted)
end

local function sendToLobby(player: Player)
	local spawns = Maps.LobbySpawns()
	local spawn = spawns[math.random(math.max(1, #spawns))]
	if not spawn then
		log:Warn("no LobbySpawn in Lobby/Spawns; %s was not moved", player.Name)
		return
	end
	seatAt(player, spawn.CFrame)
	player:SetAttribute(LOBBY_READY_ATTRIBUTE, true)
end

local function setStatus(player: Player, status: PlayerStatus)
	local entry = matchPlayers[player]
	if not entry or entry.status == status then
		return
	end
	entry.status = status
	broadcastState()
end

-- Quitting is the same shape as disconnecting: a quitter stops counting toward the end
-- conditions, so a team that all quits resolves the round instead of running over an empty house.
function RoundService:Leave(player: Player): boolean
	if not matchPlayers[player] then
		return false
	end
	if phase ~= "Countdown" and phase ~= "Active" then
		return false
	end

	matchPlayers[player] = nil
	sendToLobby(player)
	broadcastState()
	log:Info("%s left match %d", player.Name, matchId)
	return true
end

function RoundService:GetDifficulty(): RoundConfig.Difficulty
	return RoundConfig.Difficulty.Tiers[difficulty] or DEFAULT_DIFFICULTY
end

-- Seats the player back at their own house spawn, which is how a survivable catch puts them
-- outside again without giving them a different corner of the yard each time.
function RoundService:SendToEntrance(player: Player): boolean
	local entry = matchPlayers[player]
	if not entry or phase ~= "Active" then
		return false
	end
	local spawns = Loader.HouseService:PlayerSpawns()
	local spawn = spawns[entry.seat] or spawns[1]
	if not spawn then
		log:Warn("no house player spawn; %s was not moved to the entrance", player.Name)
		return false
	end
	seatAt(player, spawn.CFrame)
	return true
end

function RoundService:GetPhase(): RoundConfig.Phase
	return phase
end

function RoundService:GetMatchId(): number
	return matchId
end

function RoundService:IsInRound(player: Player): boolean
	local entry = matchPlayers[player]
	return entry ~= nil and entry.status == "Alive"
end

function RoundService:GetStatus(player: Player): PlayerStatus?
	local entry = matchPlayers[player]
	return if entry then entry.status else nil
end

function RoundService:GetPlayers(): { Player }
	local list = {}
	for player in matchPlayers do
		table.insert(list, player)
	end
	return list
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

function RoundService:StartRound(
	party: { Player },
	difficultyId: RoundConfig.DifficultyId?,
	countdownSeconds: number?
): boolean
	if not self:CanStart() then
		return false
	end
	if #party < 1 then
		return false
	end

	local HouseService = Loader.HouseService
	if not HouseService or not HouseService:Build() then
		log:Warn("house failed validation; the round will not start")
		Loader.MatchmakingService:SetOpen(true)
		return false
	end

	matchId += 1
	difficulty = if difficultyId and RoundConfig.Difficulty.Tiers[difficultyId]
		then difficultyId
		else RoundConfig.Difficulty.Default
	table.clear(matchPlayers)
	local seat = 0
	for _, player in party do
		if player.Parent then
			seat += 1
			matchPlayers[player] =
				{ player = player, status = "Alive", joinedAt = TimerKit.Now(), seat = seat }
		end
	end

	Loader.MatchmakingService:SetOpen(false)
	setPhase("Countdown", math.max(0, countdownSeconds or RoundConfig.Phases.Countdown))
	return true
end

-- Everyone left before the house opened. Nothing was played, so there is no result screen and
-- no lobby cooldown to sit through.
function RoundService:_cancelCountdown()
	table.clear(matchPlayers)
	local HouseService = Loader.HouseService
	if HouseService then
		HouseService:Teardown()
	end
	lobbyCooldown = TimerKit.Start(0)
	setPhase("Lobby", 0)
	Loader.MatchmakingService:SetOpen(true)
	log:Info("match %d cancelled: everyone left during the countdown", matchId)
end

function RoundService:_beginActive()
	local HouseService = Loader.HouseService
	local spawns = HouseService:PlayerSpawns()

	for player, entry in matchPlayers do
		local spawn = spawns[entry.seat] or spawns[1]
		if spawn then
			seatAt(player, spawn.CFrame)
		end
		player:SetAttribute(LOBBY_READY_ATTRIBUTE, false)
		GameEvents.PlayerJoinedRound:Fire(player, matchId)
		entry.joinedAt = TimerKit.Now()
	end

	setPhase("Active", RoundConfig.Phases.Active)
	GameEvents.RoundStarted:Fire(matchId, self:GetPlayers())
end

-- Checked in RoundConfig.EndConditions order: all escaped, then all caught, then the clock.
function RoundService:_resolveOutcome(): GameEvents.RoundOutcome?
	local total = 0
	for _ in matchPlayers do
		total += 1
	end
	if total == 0 then
		return "TimeUp"
	end

	if livingCount() == 0 then
		if countStatus("Escaped") > 0 then
			return "Escaped"
		end
		return "Caught"
	end

	if TimerKit.IsDone(phaseTimer) then
		return "TimeUp"
	end
	return nil
end

function RoundService:EndRound(outcome: GameEvents.RoundOutcome)
	if phase ~= "Active" and phase ~= "Countdown" then
		return
	end

	local secondsLeft = TimerKit.Remaining(phaseTimer)
	setPhase("Ending", RoundConfig.Phases.Ending)

	local everyoneEscaped = countStatus("Escaped") > 0 and livingCount() == 0 and countStatus("Caught") == 0
	for player, entry in matchPlayers do
		if player.Parent then
			local payout = Loader.RewardService:Settle(player, outcome, everyoneEscaped)
			RoundResult:FireClient(player, {
				outcome = outcome,
				status = entry.status,
				matchId = matchId,
				secondsLeft = secondsLeft,
				currency = payout.currency,
				xp = payout.xp,
			})
		end
	end

	GameEvents.RoundEnded:Fire(matchId, outcome, secondsLeft)
	log:Info("match %d ended: %s", matchId, outcome)
end

function RoundService:_returnToLobby()
	for player in matchPlayers do
		if player.Parent then
			sendToLobby(player)
		end
	end
	table.clear(matchPlayers)

	local HouseService = Loader.HouseService
	if HouseService then
		HouseService:Teardown()
	end

	lobbyCooldown = TimerKit.Start(RoundConfig.Phases.LobbyCooldown)
	setPhase("Lobby", RoundConfig.Phases.LobbyCooldown)
	Loader.MatchmakingService:SetOpen(true)
end

function RoundService:_tick()
	if phase == "Countdown" then
		if next(matchPlayers) == nil then
			self:_cancelCountdown()
		elseif TimerKit.IsDone(phaseTimer) then
			self:_beginActive()
		end
		return
	end

	if phase == "Active" then
		local outcome = self:_resolveOutcome()
		if outcome then
			self:EndRound(outcome)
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
		RoundState:FireClient(player, {
			phase = phase,
			startedAt = phaseTimer.startedAt,
			duration = phaseTimer.duration,
			matchId = matchId,
			players = statusList(),
		})
	end)

	LeaveMatch.OnServerEvent:Connect(function(player)
		self:Leave(player)
	end)

	GameEvents.PlayerEscaped:Connect(function(player)
		setStatus(player, "Escaped")
	end)

	GameEvents.PlayerCaught:Connect(function(player)
		setStatus(player, "Caught")
	end)

	local function bindPlayer(player: Player)
		player:SetAttribute(LOBBY_READY_ATTRIBUTE, false)
		player.CharacterAdded:Connect(function()
			local entry = matchPlayers[player]
			if not entry or entry.status ~= "Alive" then
				task.defer(sendToLobby, player)
			end
		end)
	end

	for _, player in Players:GetPlayers() do
		bindPlayer(player)
	end
	Players.PlayerAdded:Connect(bindPlayer)

	-- A player who leaves mid-round must stop counting toward the end conditions, or a round
	-- whose last living player disconnects never resolves.
	Players.PlayerRemoving:Connect(function(player)
		if matchPlayers[player] then
			matchPlayers[player] = nil
			broadcastState()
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
