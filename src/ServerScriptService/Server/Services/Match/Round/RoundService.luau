--!strict
-- Runs every match in this server side by side: a lobby holds up to MatchmakingConfig.MaxLocalMatches at once, a match
-- server holds one. Each match is its own record (phase, timer, mode, seats) and talks only to its own players.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local FirstMatchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FirstMatchConfig")
local MatchmakingConfig = require("@game/ReplicatedStorage/Shared/Config/Match/MatchmakingConfig")
local MatchOffersConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/MatchOffersConfig")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local TimerKit = require("@game/ReplicatedStorage/Shared/Util/Core/TimerKit")

local RoundState = Packet("RoundState")
local RequestRoundState = Packet("RequestRoundState")
local RoundResult = Packet("RoundResult")
local LeaveMatch = Packet("LeaveMatch")
local DeclineRespawn = Packet("DeclineRespawn")
local TakeOverWithMedals = Packet("TakeOverWithMedals")
local Notify = Packet("Notify")

local TICK_SECONDS = 0.25
local MIN_TANKS = 2
-- Each match's bots take fresh ids from here down, so no two matches (or the lobby's weapon range) share one.
local FIRST_BOT_ID = -100000
local IN_MATCH_ATTRIBUTE = "InMatch"
-- Set while a destroyed player may buy a Bot Takeover; the user id of the tank they drive once they have.
local CAN_TAKE_OVER_ATTRIBUTE = "CanTakeOver"
local CONTROLLED_ATTRIBUTE = "ControlledTank"
-- Set on a destroyed player while their stage waits on CONTINUE?: the server time the countdown runs out.
local RESPAWN_ENDS_ATTRIBUTE = "RespawnEndsAt"
local RESPAWN = MatchOffersConfig.StageRespawn

export type PlayerStatus = "Alive" | "Dead" | "Left"

type MatchPlayer = {
	player: Player,
	status: PlayerStatus,
	team: number,
	-- The party leader's user id when the seat came as part of a party.
	party: number?,
	-- The seat's place in the match, so a rematch seats everyone in the same order.
	order: number,
}

-- Stands in for a bot wherever a Player would go in a gameplay event (the victim of TankDamaged/TankDestroyed).
export type BotProxy = { UserId: number, Name: string, DisplayName: string, IsBot: boolean }
export type Seat = { player: Player?, bot: any?, team: number, party: number? }
-- "Solo" is a training round alone, "Bot" a practice duel against the training bot, "First" a new player's first
-- match against the rookie bot (it counts in full), "Stage" a Campaign or Daily Challenge stage (StageConfig),
-- "Custom" a game a player set up in the lobby (a room or a 1v1 challenge); nil is a real match, with or without bots
-- filling seats.
export type PracticeKind = "Solo" | "Bot" | "First" | "Stage" | "Custom"

type MatchBot = {
	proxy: BotProxy,
	status: PlayerStatus,
	team: number,
	-- The bot the seat was given (name, look, level, loadout), so a rematch brings the same bot back.
	identity: any?,
	-- A bot playing on for a team player who left: their seat, not a seat of its own.
	standIn: boolean?,
	order: number?,
}

export type Match = {
	id: number,
	phase: RoundConfig.Phase,
	timer: TimerKit.Timer,
	mode: RoundConfig.ModeId,
	practice: PracticeKind?,
	stage: string?,
	-- An ArenaConfig.MapStyles id; nil is the default ground.
	mapStyle: string?,
	players: { [Player]: MatchPlayer },
	bots: { [number]: MatchBot },
	-- Set as a custom game ends: who played it out enough for their win to count (RoundConfig.CustomWins).
	earned: { [Player]: boolean }?,
	-- Set as the round ends: the player or bot that won, even in practice, where `winner` is reported as nil.
	winnerUserId: number?,
}

local RoundService = {}

local log = Log.new("RoundService")
local matches: { [number]: Match } = {}
local matchOfPlayer: { [Player]: Match } = {}
local matchOfBot: { [number]: Match } = {}
-- The match each player last took a bot over in: one takeover per match.
local tookOver: { [Player]: number } = {}
-- Matches started by the admin /testrange: they never end on their own (BotConfig.TestRange).
local testRanges: { [number]: boolean } = {}
-- Stage matches paused on CONTINUE? after their player was destroyed, by match id (os.clock times).
local respawnWindows: { [number]: { endsAt: number, declined: boolean } } = {}
-- Stages whose CONTINUE? was passed up while a bot teammate still fought: they play on with the player spectating.
local playingOn: { [number]: boolean } = {}
-- Players watching a match they are not in (WatchService), by match id: the tank their camera opens on, if any.
type Watcher = { follow: number? }
local watchersOf: { [number]: { [Player]: Watcher } } = {}
local watchedOf: { [Player]: Match } = {}
local NO_WATCHERS: { [Player]: Watcher } = table.freeze({})
local lastMatchId = 0
local nextBotId = FIRST_BOT_ID

local function statusList(match: Match): { { userId: number, status: PlayerStatus, team: number } }
	local list: { { userId: number, status: PlayerStatus, team: number } } = {}
	for player, entry in match.players do
		table.insert(list, { userId = player.UserId, status = entry.status, team = entry.team })
	end
	for userId, entry in match.bots do
		table.insert(list, { userId = userId, status = entry.status, team = entry.team })
	end
	return list
end

local function statePayload(match: Match): { [string]: any }
	return {
		phase = match.phase,
		startedAt = match.timer.startedAt,
		duration = match.timer.duration,
		matchId = match.id,
		mode = match.mode,
		practice = match.practice,
		stage = match.stage,
		mapStyle = match.mapStyle,
		players = statusList(match),
	}
end

-- What a player outside every match is told: the lobby.
local function lobbyPayload(matchId: number?): { [string]: any }
	return {
		phase = "Lobby",
		startedAt = 0,
		duration = 0,
		matchId = matchId or 0,
		mode = RoundConfig.DefaultMode,
		players = {},
	}
end

local function watchersIn(matchId: number): { [Player]: Watcher }
	return watchersOf[matchId] or NO_WATCHERS
end

local function watcherPayload(match: Match, watcher: Watcher): { [string]: any }
	local payload = statePayload(match)
	payload.watching = true
	payload.follow = watcher.follow
	return payload
end

-- Sends a match's packet to that match's own players, and to anyone watching it.
local function fireMatch(match: Match, packet: any, data: any)
	for player in match.players do
		if player.Parent and matchOfPlayer[player] == match then
			packet:FireClient(player, data)
		end
	end
	for player in watchersIn(match.id) do
		if player.Parent then
			packet:FireClient(player, data)
		end
	end
end

local function stopWatching(player: Player, silent: boolean?): boolean
	local match = watchedOf[player]
	if not match then
		return false
	end
	watchedOf[player] = nil
	local watchers = watchersOf[match.id]
	if watchers then
		watchers[player] = nil
	end
	if not silent and player.Parent then
		RoundState:FireClient(player, lobbyPayload(match.id))
	end
	return true
end

local function releaseWatchers(match: Match, silent: boolean?)
	for player in table.clone(watchersIn(match.id)) do
		stopWatching(player, silent)
	end
	watchersOf[match.id] = nil
end

-- A stand-in bot keeps its player's user id, which a later match of theirs reuses, so look a bot up in its own match.
local function tankIn(match: Match, userId: number): any?
	for _, tank in Loader.ArenaService:Tanks(match.id) do
		if tank.userId == userId then
			return tank
		end
	end
	return nil
end

-- The bot tank a destroyed player could take over: alive, on their team in a team match, the healthiest one.
local function takeoverTank(match: Match, player: Player): any?
	local entry = match.players[player]
	if not entry or entry.status ~= "Dead" or match.phase ~= "Active" or tookOver[player] == match.id then
		return nil
	end
	if entry.team == 0 or not GameModes.IsTeams(match.mode) then
		return nil
	end
	local best: any = nil
	for userId, bot in match.bots do
		local tank: any = tankIn(match, userId)
		local usable = bot.team == entry.team and bot.status == "Alive" and tank and tank.alive and tank.bot
		if usable and (not best or tank.health > best.health) then
			best = tank
		end
	end
	return best
end

local function broadcastState(match: Match)
	local payload = statePayload(match)
	for player in match.players do
		if player.Parent and matchOfPlayer[player] == match then
			RoundState:FireClient(player, payload)
		end
	end
	for player, watcher in watchersIn(match.id) do
		if player.Parent then
			RoundState:FireClient(player, watcherPayload(match, watcher))
		end
	end
	for player in match.players do
		if matchOfPlayer[player] == match then
			player:SetAttribute(CAN_TAKE_OVER_ATTRIBUTE, if takeoverTank(match, player) then true else nil)
		end
	end
end

local function setPhase(match: Match, next: RoundConfig.Phase, duration: number)
	-- Watchers never see the result screens: they go back to the lobby as the round ends.
	if next == "Ending" then
		releaseWatchers(match)
	end
	match.phase = next
	match.timer = TimerKit.Start(duration)
	broadcastState(match)
	log:Info("match %d phase -> %s (%ds)", match.id, next, duration)
end

local function countHumans(match: Match, status: PlayerStatus): number
	local n = 0
	for _, entry in match.players do
		if entry.status == status then
			n += 1
		end
	end
	return n
end

local function countStatus(match: Match, status: PlayerStatus): number
	local n = countHumans(match, status)
	for _, entry in match.bots do
		if entry.status == status then
			n += 1
		end
	end
	return n
end

-- Bot deaths are read off the arena as well as from TankDestroyed, so one can never be missed.
local function syncBots(match: Match)
	local changed = false
	for userId, entry in match.bots do
		local tank = tankIn(match, userId)
		if entry.status == "Alive" and (not tank or not tank.alive) then
			entry.status = "Dead"
			changed = true
		end
	end
	if changed then
		broadcastState(match)
	end
end

local function clearSeat(player: Player)
	player:SetAttribute(IN_MATCH_ATTRIBUTE, nil)
	player:SetAttribute(CONTROLLED_ATTRIBUTE, nil)
	player:SetAttribute(CAN_TAKE_OVER_ATTRIBUTE, nil)
	player:SetAttribute(RESPAWN_ENDS_ATTRIBUTE, nil)
end

-- Whether any player other than `except` is still in the game and seated in `match`.
local function anyoneWatching(match: Match, except: Player?): boolean
	for player in match.players do
		if player ~= except and matchOfPlayer[player] == match and player.Parent then
			return true
		end
	end
	return false
end

local function setStatus(player: Player, status: PlayerStatus)
	local match = matchOfPlayer[player]
	local entry = match and match.players[player]
	if not match or not entry or entry.status == status then
		return
	end
	entry.status = status
	broadcastState(match)
end

-- The last tank standing: a player, or else the user id of a bot.
local function soleSurvivor(match: Match): (Player?, number?)
	for player, entry in match.players do
		if entry.status == "Alive" then
			return player, player.UserId
		end
	end
	for userId, entry in match.bots do
		if entry.status == "Alive" then
			return nil, userId
		end
	end
	return nil, nil
end

local function aliveTeams(match: Match): { number }
	local seen: { [number]: boolean } = {}
	local teams = {}
	local function note(entry: { status: PlayerStatus, team: number })
		if entry.status == "Alive" and not seen[entry.team] then
			seen[entry.team] = true
			table.insert(teams, entry.team)
		end
	end
	for _, entry in match.players do
		note(entry)
	end
	for _, entry in match.bots do
		note(entry)
	end
	return teams
end

-- A stage whose player is destroyed waits for them to respawn or give up, instead of handing the bots the win.
local function awaitsRespawn(match: Match): boolean
	return match.practice == "Stage"
		and match.phase == "Active"
		and not playingOn[match.id]
		and countHumans(match, "Alive") == 0
		and countHumans(match, "Dead") > 0
end

local function paintRespawn(match: Match, endsAt: number?)
	local serverEnd = if endsAt then Workspace:GetServerTimeNow() + (endsAt - os.clock()) else nil
	for player, entry in match.players do
		local waiting = entry.status == "Dead" and matchOfPlayer[player] == match
		player:SetAttribute(RESPAWN_ENDS_ATTRIBUTE, if waiting then serverEnd else nil)
	end
end

local function closeRespawn(match: Match)
	respawnWindows[match.id] = nil
	paintRespawn(match, nil)
end

local function teammateFights(match: Match): boolean
	if not GameModes.IsTeams(match.mode) then
		return false
	end
	for _, entry in match.players do
		if entry.team ~= 0 then
			for _, bot in match.bots do
				if bot.team == entry.team and bot.status == "Alive" then
					return true
				end
			end
		end
	end
	return false
end

local function firstAliveOf(match: Match, team: number): Player?
	for player, entry in match.players do
		if entry.status == "Alive" and entry.team == team then
			return player
		end
	end
	return nil
end

function RoundService:Get(matchId: number?): Match?
	return if matchId then matches[matchId] else nil
end

-- The match `player` is seated in (until it closes, results screen included).
function RoundService:MatchOf(player: Player): Match?
	return matchOfPlayer[player]
end

function RoundService:Matches(): { Match }
	local list = {}
	for _, match in matches do
		table.insert(list, match)
	end
	return list
end

function RoundService:Fire(matchId: number, packet: any, data: any)
	local match = matches[matchId]
	if match then
		fireMatch(match, packet, data)
	end
end

-- The match `player` watches without playing in it (WatchService), if any.
function RoundService:WatchedMatch(player: Player): Match?
	return watchedOf[player]
end

-- The match `player` sees: the one they are seated in, else the one they watch.
function RoundService:ViewedMatch(player: Player): Match?
	return matchOfPlayer[player] or watchedOf[player]
end

function RoundService:Watchers(matchId: number): { Player }
	local list = {}
	for player in watchersIn(matchId) do
		table.insert(list, player)
	end
	return list
end

-- Adds `player` to match `matchId`'s watchers and tells them its state; WatchService checks who may first.
-- `follow` is the user id of the tank the camera opens on.
function RoundService:Watch(player: Player, matchId: number, follow: number?): boolean
	local match = matches[matchId]
	if not match or matchOfPlayer[player] or not player.Parent then
		return false
	end
	if watchedOf[player] ~= match then
		stopWatching(player, true)
	end
	local watchers: { [Player]: Watcher } = watchersOf[match.id] or {}
	watchersOf[match.id] = watchers
	local watcher = { follow = follow }
	watchers[player] = watcher
	watchedOf[player] = match
	RoundState:FireClient(player, watcherPayload(match, watcher))
	return true
end

-- Sends a watcher back to the lobby; `silent` skips telling them. False when they were not watching.
function RoundService:StopWatching(player: Player, silent: boolean?): boolean
	return stopWatching(player, silent)
end

function RoundService:MapStyle(matchId: number?): string?
	local match = self:Get(matchId)
	return if match then match.mapStyle else nil
end

-- Ends match `matchId`'s result screen now, for a rematch on the same server.
function RoundService:Close(matchId: number)
	local match = matches[matchId]
	if match then
		self:_close(match)
	end
end

function RoundService:GetPhase(matchId: number?): RoundConfig.Phase
	local match = self:Get(matchId)
	return if match then match.phase else "Lobby"
end

function RoundService:GetMode(matchId: number?): RoundConfig.ModeId
	local match = self:Get(matchId)
	return if match then match.mode else RoundConfig.DefaultMode :: RoundConfig.ModeId
end

-- "Bot" for a practice duel, "Solo" for a training round, "First" for a new player's first match, nil for a real one.
function RoundService:PracticeKind(matchId: number?): PracticeKind?
	local match = self:Get(matchId)
	return if match then match.practice else nil
end

-- The StageConfig stage match `matchId` plays, if it is one.
function RoundService:Stage(matchId: number?): StageConfig.Stage?
	local match = self:Get(matchId)
	local id = match and match.stage
	return if id then StageConfig.Get(id) else nil
end

-- Practice that pays like the practice duel: nobody wins for rewards, quests or streaks, and bots carry no stand-in.
-- Custom games count the same way, so friends can't trade wins for rewards, and so does a training round alone.
local function unscored(match: Match): boolean
	return match.practice == "Solo" or match.practice == "Bot" or match.practice == "Stage" or match.practice == "Custom"
end

local function earnedWins(match: Match): { [Player]: boolean }?
	if match.practice ~= "Custom" then
		return nil
	end
	local rule = RoundConfig.CustomWins
	local lasted = TimerKit.Elapsed(match.timer) >= rule.MinSeconds
	local earned = {}
	for player, entry in match.players do
		local tank = Loader.ArenaService:TankOf(player)
		earned[player] = lasted
			and entry.status ~= "Left"
			and tank ~= nil
			and Loader.TurnService:TurnsTaken(tank) >= rule.MinTurns
	end
	return earned
end

-- Whether `player`'s win in custom game `matchId` counts for rewards and quests (RoundConfig.CustomWins).
function RoundService:EarnedWin(matchId: number, player: Player): boolean
	local match = matches[matchId]
	local earned = match and match.earned
	return earned ~= nil and earned[player] == true
end

function RoundService:GetPlayers(matchId: number?): { Player }
	local match = self:Get(matchId)
	local list = {}
	if match then
		for player in match.players do
			table.insert(list, player)
		end
	end
	return list
end

function RoundService:AliveCount(matchId: number?): number
	local match = self:Get(matchId)
	return if match then countStatus(match, "Alive") else 0
end

function RoundService:SecondsRemaining(matchId: number?): number
	local match = self:Get(matchId)
	return if match then TimerKit.Remaining(match.timer) else 0
end

local function matchOfWho(who: any): Match?
	if typeof(who) == "Instance" then
		return matchOfPlayer[who :: Player]
	end
	return if type(who) == "table" and type(who.UserId) == "number" then matchOfBot[who.UserId] else nil
end

-- `who` is a Player or a bot's stand-in.
function RoundService:GetTeam(who: any): number
	local match = matchOfWho(who)
	if not match then
		return 0
	end
	if typeof(who) == "Instance" then
		local entry = match.players[who :: Player]
		return if entry then entry.team else 0
	end
	local entry = match.bots[who.UserId]
	return if entry then entry.team else 0
end

function RoundService:AreTeammates(a: any, b: any): boolean
	local team = self:GetTeam(a)
	return team ~= 0 and team == self:GetTeam(b) and matchOfWho(a) == matchOfWho(b)
end

function RoundService:IsInRound(player: Player): boolean
	local match = matchOfPlayer[player]
	local entry = match and match.players[player]
	return match ~= nil
		and entry ~= nil
		and entry.status == "Alive"
		and (match.phase == "Countdown" or match.phase == "Active")
end

-- In match `matchId` when given, which still knows a player who has left it; else in the match they are seated in.
function RoundService:GetStatus(player: Player, matchId: number?): PlayerStatus?
	local match = if matchId then matches[matchId] else matchOfPlayer[player]
	local entry = match and match.players[player]
	return if entry then entry.status else nil
end

-- The stand-in for the bot with `userId`, for gameplay events; nil for anyone else. The practice duel's training bot
-- has none, so damage and kills on it earn nothing.
function RoundService:WinnerUserId(matchId: number): number?
	local match = matches[matchId]
	return match and match.winnerUserId
end

function RoundService:BotProxy(userId: number): BotProxy?
	local match = matchOfBot[userId]
	local entry = match and match.bots[userId]
	return if entry and match and not unscored(match) then entry.proxy else nil
end

function RoundService:SetTestRange(matchId: number)
	testRanges[matchId] = true
end

function RoundService:IsTestRange(matchId: number): boolean
	return testRanges[matchId] == true
end

-- Counts a revived tank (a test range's /respawn) as alive again, for the player or bot behind it.
function RoundService:Revive(matchId: number, userId: number)
	local match = matches[matchId]
	if not match then
		return
	end
	local bot = match.bots[userId]
	if bot then
		bot.status = "Alive"
	end
	for player, entry in match.players do
		if player.UserId == userId then
			entry.status = "Alive"
		end
	end
	broadcastState(match)
end

function RoundService:CanTakeOver(player: Player): boolean
	local match = matchOfPlayer[player]
	return match ~= nil and takeoverTank(match, player) ~= nil
end

-- A paid Bot Takeover: the destroyed player drives their healthiest bot teammate's tank and counts as alive again
-- (so LeaveDead no longer applies). When that tank is destroyed, TankDestroyed marks the player Dead and syncBots
-- the bot.
function RoundService:TakeOverBot(player: Player): boolean
	local match = matchOfPlayer[player]
	local tank = match and takeoverTank(match, player)
	if not match or not tank then
		return false
	end
	tookOver[player] = match.id
	Loader.ArenaService:GiveControl(player, tank)
	player:SetAttribute(CONTROLLED_ATTRIBUTE, tank.userId)
	setStatus(player, "Alive")
	log:Info("%s took over bot %d in match %d", player.Name, tank.userId, match.id)
	return true
end

-- True while match `matchId` is paused on its player's CONTINUE?: no turns run until they respawn or give up.
function RoundService:AwaitsRespawn(matchId: number): boolean
	local match = matches[matchId]
	return match ~= nil and awaitsRespawn(match)
end

function RoundService:CanRespawn(player: Player): boolean
	local match = matchOfPlayer[player]
	local entry = match and match.players[player]
	local window = match and respawnWindows[match.id]
	return match ~= nil and entry ~= nil and entry.status == "Dead" and window ~= nil and not window.declined
		and awaitsRespawn(match)
end

-- The purchase prompt is open, so the countdown waits for it rather than racing the payment.
function RoundService:HoldRespawn(player: Player)
	local match = matchOfPlayer[player]
	local window = match and respawnWindows[match.id]
	if match and window and not window.declined then
		window.endsAt = math.max(window.endsAt, os.clock() + RESPAWN.PromptGraceSeconds)
		paintRespawn(match, window.endsAt)
	end
end

-- A paid stage respawn: the player's own tank comes back at full health where it fell, and the turns go on.
function RoundService:Respawn(player: Player): boolean
	local match = matchOfPlayer[player]
	local tank = Loader.ArenaService:TankOf(player)
	if not match or not tank or not self:CanRespawn(player) then
		return false
	end
	closeRespawn(match)
	Loader.ArenaService:Revive(tank)
	setStatus(player, "Alive")
	Loader.TurnService:Resume(match.id)
	log:Info("%s respawned in stage match %d", player.Name, match.id)
	return true
end

-- Room for another match in this server: a lobby runs up to MaxLocalMatches at once, a match server just its own.
function RoundService:CanStart(): boolean
	local running = 0
	for _ in matches do
		running += 1
	end
	return running < MatchmakingConfig.MaxLocalMatches
end

-- Sends a player out of a round that plays on without them, paid now for what they did: back to this lobby, or
-- home from a match server. They keep their entry (and status), so their team and the verdict don't change.
local function release(match: Match, player: Player, outcome: GameEvents.RoundOutcome): number
	local payout = Loader.RewardService:Settle(player, outcome, nil, false)
	matchOfPlayer[player] = nil
	clearSeat(player)
	if ServerRole.IsMatchServer() then
		Loader.MatchServerService:SendHomeNow(player)
	else
		RoundState:FireClient(player, lobbyPayload(match.id))
	end
	return payout.currency
end

-- What happens to a leaver's tank: a taken-over bot goes back to its bot; in a team match their own tank gets a
-- stand-in bot (RoundConfig.Leavers) that counts for their team; otherwise it leaves the field. Returns whether a bot
-- now drives it.
local function handOff(match: Match, player: Player, entry: MatchPlayer): boolean
	local arena = Loader.ArenaService
	local tank = arena:TankOf(player)
	if not tank or not tank.alive then
		arena:Remove(player)
		return false
	end
	local bot = match.bots[tank.userId]
	if bot then
		arena:HandToBot(player, bot.proxy.DisplayName)
		Loader.TurnService:Pass(tank)
		return true
	end
	if not (RoundConfig.Leavers.StandInBots and GameModes.IsTeams(match.mode)) then
		arena:Remove(player)
		return false
	end
	local name = player.DisplayName .. RoundConfig.Leavers.StandInSuffix
	match.bots[tank.userId] = {
		proxy = { UserId = tank.userId, Name = player.Name, DisplayName = name, IsBot = true },
		status = "Alive",
		team = entry.team,
		standIn = true,
	}
	matchOfBot[tank.userId] = match
	arena:HandToBot(player, name)
	Loader.TurnService:Pass(tank)
	return true
end

-- Quitting and being dropped are the same shape: the player stops counting as alive and their tank is handed off
-- (handOff), so the rest of the round resolves without waiting on them; everyone still playing is told. One still in
-- the game is sent out with the quitter's cut. `reason` is why, for analytics: "Quit" (the default), "Idle" or
-- "Disconnected".
function RoundService:Drop(player: Player, reason: string?): boolean
	local match = matchOfPlayer[player]
	local entry = match and match.players[player]
	if not match or not entry or entry.status ~= "Alive" then
		return false
	end
	if match.phase ~= "Countdown" and match.phase ~= "Active" then
		return false
	end
	setStatus(player, "Left")
	GameEvents.PlayerLeftRound:Fire(player, reason or "Quit")
	local standIn = handOff(match, player, entry)
	if reason == "Disconnected" then
		clearSeat(player)
		log:Info("%s disconnected from match %d", player.Name, match.id)
	else
		local medals = release(match, player, if anyoneWatching(match, player) then "Draw" else "Abandoned")
		log:Info("%s left match %d (%s, +%d medals)", player.Name, match.id, reason or "Quit", medals)
	end
	local text = `{player.DisplayName} left the match` .. (if standIn then " - a bot plays on for them" else "")
	fireMatch(match, Notify, { text = text, kind = "info" })
	return true
end

local function knownStyle(styleId: string): boolean
	for _, style in ArenaConfig.MapStyles do
		if style.id == styleId then
			return true
		end
	end
	return false
end

-- Starts a round with `seats` already seated (parties together, teams decided, bots filling the rest), so teams
-- follow them rather than being reshuffled. Players who left, or who are still seated in another match, are skipped.
-- Returns whether it started, and the new match's id.
function RoundService:StartMatch(
	startMode: RoundConfig.ModeId,
	seats: { Seat },
	kind: PracticeKind?,
	stageId: string?,
	mapStyle: string?
): (boolean, number?)
	if not self:CanStart() then
		return false, nil
	end
	local modeConfig = RoundConfig.Modes[startMode]
	local kept: { Seat } = {}
	local humans = 0
	for _, seat in seats do
		local player = seat.player
		if seat.bot then
			-- Every match's bots get ids of their own, so two practice duels never share the training bot's.
			local bot = table.clone(seat.bot)
			bot.userId = nextBotId
			nextBotId -= 1
			table.insert(kept, { bot = bot, team = seat.team })
		elseif player and player.Parent and not matchOfPlayer[player] then
			table.insert(kept, seat)
			humans += 1
		end
	end
	local minimum = if kind == "Solo" then 1 else MIN_TANKS
	if humans < 1 or #kept < minimum or #kept > modeConfig.maxPlayers then
		return false, nil
	end

	if kind == "Stage" and not (stageId and StageConfig.Get(stageId)) then
		log:Warn("stage match started with unknown stage %s", tostring(stageId))
	end
	if not mapStyle and kind == "Stage" and stageId and StageConfig.IsDaily(stageId) then
		local styles = StageConfig.DailyMapStyles
		mapStyle = styles[math.random(1, #styles)]
	end
	if mapStyle and not knownStyle(mapStyle) then
		log:Warn("unknown map style %s: the default ground is used", mapStyle)
	end
	lastMatchId += 1
	local match: Match = {
		id = lastMatchId,
		phase = "Countdown",
		timer = TimerKit.Start(0),
		mode = startMode,
		practice = kind,
		stage = if kind == "Stage" and stageId and StageConfig.Get(stageId) then stageId else nil,
		mapStyle = mapStyle,
		players = {},
		bots = {},
	}
	for order, seat in kept do
		local player, bot = seat.player, seat.bot
		if player then
			match.players[player] =
				{ player = player, status = "Alive", team = seat.team, party = seat.party, order = order }
		elseif bot then
			match.bots[bot.userId] = {
				proxy = { UserId = bot.userId, Name = bot.name, DisplayName = bot.displayName, IsBot = true },
				status = "Alive",
				team = seat.team,
				identity = bot,
				order = order,
			}
		end
	end
	-- Registered before the arena is built, so the arena's first state reaches the match's players.
	matches[match.id] = match
	for player in match.players do
		stopWatching(player)
		matchOfPlayer[player] = match
		player:SetAttribute(IN_MATCH_ATTRIBUTE, true)
	end
	for userId in match.bots do
		matchOfBot[userId] = match
	end
	if not Loader.ArenaService:Build(kept :: any, match.id, startMode) then
		log:Warn("arena failed to build; match %d will not start", match.id)
		self:_close(match, true)
		return false, nil
	end

	setPhase(match, "Countdown", RoundConfig.Phases.Countdown)
	return true, match.id
end

export type RosterSeat = { player: Player?, team: number, party: number?, bot: any? }

-- Match `matchId`'s seats as they were dealt, in order: every player who started it (left or not) and every bot that
-- had a seat of its own. A rematch seats from this.
function RoundService:Roster(matchId: number): { RosterSeat }
	local match = matches[matchId]
	local rows: { { seat: RosterSeat, order: number } } = {}
	if not match then
		return {}
	end
	for player, entry in match.players do
		table.insert(rows, { seat = { player = player, team = entry.team, party = entry.party }, order = entry.order })
	end
	for _, bot in match.bots do
		if bot.identity and not bot.standIn then
			table.insert(rows, { seat = { team = bot.team, bot = table.clone(bot.identity) }, order = bot.order or 0 })
		end
	end
	table.sort(rows, function(a, b)
		return a.order < b.order
	end)
	local list: { RosterSeat } = {}
	for _, row in rows do
		table.insert(list, row.seat)
	end
	return list
end

-- A destroyed player may go before the round is over: paid now for what they did (no win share, but no quitter's cut
-- either), then sent home. They stay in the match as Dead.
function RoundService:LeaveDead(player: Player): boolean
	local match = matchOfPlayer[player]
	local entry = match and match.players[player]
	if not match or not entry or entry.status ~= "Dead" or match.phase ~= "Active" then
		return false
	end
	local medals = release(match, player, "Draw")
	log:Info("%s left match %d after being destroyed (+%d medals)", player.Name, match.id, medals)
	return true
end

-- Players done with the result screen (LOBBY, or PLAY AGAIN) leave it now instead of when the round closes: back to
-- this lobby, or home from a match server. False when none of them was on one.
function RoundService:LeaveEnding(players: { Player }): boolean
	local leaving: { Player } = {}
	for _, player in players do
		local match = matchOfPlayer[player]
		if match and match.phase == "Ending" then
			matchOfPlayer[player] = nil
			clearSeat(player)
			table.insert(leaving, player)
			-- Studio's pretend match server has no trip home, so its leavers come back to the lobby here.
			if not ServerRole.IsMatchServer() or not ServerRole.CanTeleport() then
				RoundState:FireClient(player, lobbyPayload(match.id))
			end
		end
	end
	if #leaving > 0 and ServerRole.IsMatchServer() then
		Loader.MatchServerService:SendHome(leaving)
	end
	return #leaving > 0
end

-- Forgets a match and sends its players back to the lobby. `silent` skips telling anyone (it never started).
function RoundService:_close(match: Match, silent: boolean?)
	releaseWatchers(match, silent)
	matches[match.id] = nil
	testRanges[match.id] = nil
	respawnWindows[match.id] = nil
	playingOn[match.id] = nil
	for player in match.players do
		if matchOfPlayer[player] == match then
			matchOfPlayer[player] = nil
			clearSeat(player)
			if not silent and player.Parent then
				RoundState:FireClient(player, lobbyPayload(match.id))
			end
		end
	end
	for userId in match.bots do
		matchOfBot[userId] = nil
	end
	Loader.ArenaService:Teardown(match.id)
	if not silent then
		GameEvents.MatchClosed:Fire(match.id)
	end
end

function RoundService:_cancelCountdown(match: Match)
	log:Info("match %d cancelled: too few players left during the countdown", match.id)
	self:_close(match)
end

function RoundService:_beginActive(match: Match)
	setPhase(match, "Active", 0)
	-- Whoever left during the countdown never started the round.
	local starting: { Player } = {}
	for player, entry in match.players do
		if entry.status == "Alive" and matchOfPlayer[player] == match then
			table.insert(starting, player)
			GameEvents.PlayerJoinedRound:Fire(player, match.id)
		end
	end
	GameEvents.RoundStarted:Fire(match.id, starting)
end

type Verdict = { outcome: GameEvents.RoundOutcome, winner: Player?, winnerTeam: number?, winnerId: number? }

-- How an Active round stands once nobody is left to beat: nil while it plays on.
local function verdict(match: Match): Verdict?
	if testRanges[match.id] then
		return nil
	end
	if GameModes.IsTeams(match.mode) then
		local teams = aliveTeams(match)
		if #teams >= 2 then
			return nil
		end
		if #teams == 1 then
			return { outcome = "Won", winner = firstAliveOf(match, teams[1]), winnerTeam = teams[1] }
		end
	elseif countStatus(match, "Alive") >= (if match.practice == "Solo" then 1 else 2) then
		return nil
	end
	if countStatus(match, "Alive") == 1 then
		local survivor, survivorId = soleSurvivor(match)
		return { outcome = "Won", winner = survivor, winnerId = survivorId }
	elseif countStatus(match, "Left") == 0 or countStatus(match, "Dead") > 0 then
		return { outcome = "Draw" }
	end
	return { outcome = "Abandoned" }
end

-- A stage lost with several bots still standing: the healthiest one (or the first team left) takes it.
local function botsWin(match: Match): Verdict
	if GameModes.IsTeams(match.mode) then
		return { outcome = "Won", winnerTeam = aliveTeams(match)[1] }
	end
	local best: number? = nil
	local bestHealth = -1
	for userId, bot in match.bots do
		local tank: any = tankIn(match, userId)
		if bot.status == "Alive" and tank and tank.health > bestHealth then
			best, bestHealth = userId, tank.health
		end
	end
	return { outcome = "Won", winnerId = best }
end

-- True once match `matchId`'s Active round has a result, so the shot that settled it can play out before it ends.
function RoundService:IsDecided(matchId: number): boolean
	local match = matches[matchId]
	if not match or match.phase ~= "Active" then
		return false
	end
	-- Unscored matches report no bot deaths through TankDestroyed, so the shot that just killed one counts only once
	-- the arena is read.
	syncBots(match)
	return verdict(match) ~= nil
end

-- `winnerId` names a bot that won (bots are not Players, so `winner` is nil for them).
function RoundService:EndRound(
	matchId: number,
	outcome: GameEvents.RoundOutcome,
	winner: Player?,
	winnerTeam: number?,
	winnerId: number?
)
	local match = matches[matchId]
	if not match or match.phase ~= "Active" then
		return
	end

	closeRespawn(match)
	match.earned = earnedWins(match)
	local ending = if match.practice == "First"
		then FirstMatchConfig.ResultsSeconds
		else RoundConfig.Phases.Ending + RoundConfig.Phases.EndingChoice
	setPhase(match, "Ending", ending)
	for player in match.players do
		clearSeat(player)
	end
	local winnerUserId = if winner then winner.UserId else winnerId
	match.winnerUserId = winnerUserId
	-- A practice duel against the training bot reports nobody as the winner to rewards, quests or streaks; the
	-- result screen still names who actually won. Bots filling a real match change nothing: it counts in full.
	local scored = not unscored(match)
	local earned = match.earned or {}
	if not scored and not (winner and earned[winner]) then
		winner = nil
	end
	for player, entry in match.players do
		if player.Parent and matchOfPlayer[player] == match then
			local teamWon = if GameModes.IsTeams(match.mode) and not scored and not earned[player]
				then false
				elseif GameModes.IsTeams(match.mode)
				then winnerTeam ~= nil and entry.team == winnerTeam and entry.status ~= "Left"
				else nil
			local payout = Loader.RewardService:Settle(player, outcome, winner, teamWon)
			RoundResult:FireClient(player, {
				outcome = outcome,
				status = entry.status,
				mode = match.mode,
				winnerTeam = winnerTeam,
				team = entry.team,
				winnerUserId = winnerUserId,
				matchId = match.id,
				practice = match.practice,
				currency = payout.currency,
				xp = payout.xp,
				damage = payout.damage,
				kills = payout.kills,
				accountXp = payout.accountXp,
				medalBoost = payout.medalBoost,
				xpBoost = payout.xpBoost,
				totalXp = tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0,
			})
		end
	end

	GameEvents.RoundEnded:Fire(match.id, outcome, winner)
	if GameModes.IsTeams(match.mode) then
		GameEvents.TeamRoundEnded:Fire(match.id, winnerTeam)
	end
	log:Info("match %d ended: %s", match.id, outcome)
end

function RoundService:_tickMatch(match: Match)
	syncBots(match)
	if match.phase == "Countdown" then
		if
			countHumans(match, "Alive") == 0
			or countStatus(match, "Alive") < (if match.practice == "Solo" then 1 else MIN_TANKS)
			or (GameModes.IsTeams(match.mode) and #aliveTeams(match) < 2)
		then
			self:_cancelCountdown(match)
		elseif TimerKit.IsDone(match.timer) then
			self:_beginActive(match)
		end
		return
	end

	if match.phase == "Active" then
		-- Once every player has left (destroyed ones included), nobody is watching the bots play on.
		if not anyoneWatching(match) then
			RoundService:EndRound(match.id, "Abandoned", nil)
			return
		end
		-- The shot that settles the round plays out (its blasts and the death explosion) before the round ends.
		local turns = Loader.TurnService
		if turns and turns:IsResolving(match.id) then
			return
		end
		if awaitsRespawn(match) then
			local window = respawnWindows[match.id]
			if not window then
				local opened = { endsAt = os.clock() + RESPAWN.ContinueSeconds, declined = false }
				respawnWindows[match.id] = opened
				paintRespawn(match, opened.endsAt)
				return
			end
			if not window.declined and os.clock() < window.endsAt then
				return
			end
			closeRespawn(match)
			if teammateFights(match) then
				playingOn[match.id] = true
				Loader.TurnService:Resume(match.id)
				return
			end
			local lost = verdict(match) or botsWin(match)
			RoundService:EndRound(match.id, lost.outcome, lost.winner, lost.winnerTeam, lost.winnerId)
			return
		end
		local result = verdict(match)
		if result then
			RoundService:EndRound(match.id, result.outcome, result.winner, result.winnerTeam, result.winnerId)
		end
		return
	end

	local rematching = Loader.RematchService and Loader.RematchService:IsStarting(match.id)
	if match.phase == "Ending" and not rematching and (TimerKit.IsDone(match.timer) or not anyoneWatching(match)) then
		self:_close(match)
	end
end

function RoundService:Init() end

function RoundService:Start()
	PacketGuard.connect(RequestRoundState, "RequestRoundState", 1, function(player)
		local match = matchOfPlayer[player]
		local watched = watchedOf[player]
		local watcher = watched and watchersIn(watched.id)[player]
		if not match and watched and watcher then
			RoundState:FireClient(player, watcherPayload(watched, watcher))
			return
		end
		RoundState:FireClient(player, if match then statePayload(match) else lobbyPayload())
	end)

	-- The Medal price of a Bot Takeover: paid first, refunded if the bot was gone by then.
	TakeOverWithMedals.OnServerEvent:Connect(function(player)
		if not PacketGuard.allow(player, "TakeOverWithMedals", 1) or not self:CanTakeOver(player) then
			return
		end
		local price = MatchOffersConfig.BotTakeover.Medals
		local Currency = Loader.CurrencyService
		if not Currency:Spend(player, "Medals", price, "BotTakeover") then
			Notify:FireClient(player, { text = `You need {price} Medals to take over a bot`, kind = "warn" })
			return
		end
		if not self:TakeOverBot(player) then
			Currency:Grant(player, "Medals", price, "BotTakeoverRefund")
			return
		end
		Notify:FireClient(player, { text = "You're driving your teammate's tank!", kind = "success" })
	end)

	DeclineRespawn.OnServerEvent:Connect(function(player)
		local match = matchOfPlayer[player]
		local window = match and respawnWindows[match.id]
		if window and self:CanRespawn(player) then
			window.declined = true
		end
	end)

	LeaveMatch.OnServerEvent:Connect(function(player)
		if Loader.RematchService:Choose(player, "Lobby") then
			return
		end
		if not self:LeaveEnding({ player }) and not self:LeaveDead(player) then
			self:Drop(player, "Quit")
		end
	end)

	GameEvents.TankDestroyed:Connect(function(victim: any)
		if typeof(victim) == "Instance" then
			setStatus(victim :: Player, "Dead")
			return
		end
		local userId = if type(victim) == "table" then victim.UserId else nil
		local match = if type(userId) == "number" then matchOfBot[userId] else nil
		local entry = if match and userId then match.bots[userId] else nil
		if match and entry and entry.status ~= "Dead" then
			entry.status = "Dead"
			broadcastState(match)
		end
	end)

	-- A player who disconnects must stop counting as alive, or a round whose last living
	-- opponent disconnects never resolves. Their entry stays (as Left, or Dead) for the verdict until the round ends.
	Players.PlayerRemoving:Connect(function(player)
		tookOver[player] = nil
		stopWatching(player, true)
		local match = matchOfPlayer[player]
		if not match then
			return
		end
		self:Drop(player, "Disconnected")
		matchOfPlayer[player] = nil
		if match.phase == "Ending" then
			match.players[player] = nil
		end
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			for _, match in table.clone(matches) do
				local ok, err = pcall(function()
					self:_tickMatch(match)
				end)
				if not ok then
					log:Error("match %d tick failed: %s", match.id, tostring(err))
				end
			end
		end
	end)
end

return RoundService
