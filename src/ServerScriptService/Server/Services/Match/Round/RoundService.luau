--!strict
-- Runs every match in this server side by side: a lobby holds up to MatchmakingConfig.MaxLocalMatches at once, a match
-- server holds one. Each match is its own record (phase, timer, mode, seats) and talks only to its own players.
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local MatchmakingConfig = require("@game/ReplicatedStorage/Shared/Config/Match/MatchmakingConfig")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local TimerKit = require("@game/ReplicatedStorage/Shared/Util/Core/TimerKit")

local RoundState = Packet("RoundState")
local RequestRoundState = Packet("RequestRoundState")
local RoundResult = Packet("RoundResult")
local LeaveMatch = Packet("LeaveMatch")

local TICK_SECONDS = 0.25
local MIN_TANKS = 2
-- Each match's bots take fresh ids from here down, so no two matches (or the lobby's weapon range) share one.
local FIRST_BOT_ID = -100000
local IN_MATCH_ATTRIBUTE = "InMatch"
-- Set while a destroyed player may buy a Bot Takeover; the user id of the tank they drive once they have.
local CAN_TAKE_OVER_ATTRIBUTE = "CanTakeOver"
local CONTROLLED_ATTRIBUTE = "ControlledTank"

export type PlayerStatus = "Alive" | "Dead" | "Left"

type MatchPlayer = {
	player: Player,
	status: PlayerStatus,
	team: number,
}

-- Stands in for a bot wherever a Player would go in a gameplay event (the victim of TankDamaged/TankDestroyed).
export type BotProxy = { UserId: number, Name: string, DisplayName: string, IsBot: boolean }
export type Seat = { player: Player?, bot: any?, team: number }
-- "Solo" is a training round alone, "Bot" a practice duel against the training bot, "First" a new player's first
-- match against the rookie bot (it counts in full), "Stage" a Campaign or Daily Challenge stage (StageConfig),
-- "Custom" a game a player set up in the lobby (a room or a 1v1 challenge); nil is a real match, with or without bots
-- filling seats.
export type PracticeKind = "Solo" | "Bot" | "First" | "Stage" | "Custom"

type MatchBot = {
	proxy: BotProxy,
	status: PlayerStatus,
	team: number,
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

-- Sends a match's packet to that match's own players only.
local function fireMatch(match: Match, packet: any, data: any)
	for player in match.players do
		if player.Parent and matchOfPlayer[player] == match then
			packet:FireClient(player, data)
		end
	end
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
		local tank: any = Loader.ArenaService:TankById(userId)
		local usable = bot.team == entry.team and bot.status == "Alive" and tank and tank.alive and tank.bot
		if usable and (not best or tank.health > best.health) then
			best = tank
		end
	end
	return best
end

local function broadcastState(match: Match)
	fireMatch(match, RoundState, statePayload(match))
	for player in match.players do
		if matchOfPlayer[player] == match then
			player:SetAttribute(CAN_TAKE_OVER_ATTRIBUTE, if takeoverTank(match, player) then true else nil)
		end
	end
end

local function setPhase(match: Match, next: RoundConfig.Phase, duration: number)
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
		local tank = Loader.ArenaService:TankById(userId)
		if entry.status == "Alive" and (not tank or not tank.alive) then
			entry.status = "Dead"
			changed = true
		end
	end
	if changed then
		broadcastState(match)
	end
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
-- Custom games count the same way, so friends can't trade wins for rewards.
local function unscored(match: Match): boolean
	return match.practice == "Bot" or match.practice == "Stage" or match.practice == "Custom"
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

function RoundService:GetStatus(player: Player): PlayerStatus?
	local match = matchOfPlayer[player]
	local entry = match and match.players[player]
	return if entry then entry.status else nil
end

-- The stand-in for the bot with `userId`, for gameplay events; nil for anyone else. The practice duel's training bot
-- has none, so damage and kills on it earn nothing.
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

-- Room for another match in this server: a lobby runs up to MaxLocalMatches at once, a match server just its own.
function RoundService:CanStart(): boolean
	local running = 0
	for _ in matches do
		running += 1
	end
	return running < MatchmakingConfig.MaxLocalMatches
end

-- Quitting and being dropped are the same shape: the player stops counting as alive and their
-- tank leaves the arena, so the rest of the round resolves without waiting on them.
-- `reason` is why, for analytics: "Quit" (the default), "Idle" or "Disconnected".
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
	player:SetAttribute(IN_MATCH_ATTRIBUTE, nil)
	player:SetAttribute(CONTROLLED_ATTRIBUTE, nil)
	player:SetAttribute(CAN_TAKE_OVER_ATTRIBUTE, nil)
	GameEvents.PlayerLeftRound:Fire(player, reason or "Quit")
	Loader.ArenaService:Remove(player)
	log:Info("%s left match %d", player.Name, match.id)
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
	for _, seat in kept do
		local player, bot = seat.player, seat.bot
		if player then
			match.players[player] = { player = player, status = "Alive", team = seat.team }
		elseif bot then
			match.bots[bot.userId] = {
				proxy = { UserId = bot.userId, Name = bot.name, DisplayName = bot.displayName, IsBot = true },
				status = "Alive",
				team = seat.team,
			}
		end
	end
	-- Registered before the arena is built, so the arena's first state reaches the match's players.
	matches[match.id] = match
	for player in match.players do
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

-- Forgets a match and sends its players back to the lobby. `silent` skips telling anyone (it never started).
-- Players done with the result screen (LOBBY, or PLAY AGAIN) leave it now instead of when the round closes: back to
-- this lobby, or home from a match server. False when none of them was on one.
-- A destroyed player may go before the round is over: paid now for what they did (no win share, but no quitter's cut
-- either), then sent home. They stay in the match as Dead, so their team and the verdict don't change.
function RoundService:LeaveDead(player: Player): boolean
	local match = matchOfPlayer[player]
	local entry = match and match.players[player]
	if not match or not entry or entry.status ~= "Dead" or match.phase ~= "Active" then
		return false
	end
	local payout = Loader.RewardService:Settle(player, "Draw", nil, false)
	matchOfPlayer[player] = nil
	player:SetAttribute(IN_MATCH_ATTRIBUTE, nil)
	player:SetAttribute(CONTROLLED_ATTRIBUTE, nil)
	player:SetAttribute(CAN_TAKE_OVER_ATTRIBUTE, nil)
	log:Info("%s left match %d after being destroyed (+%d medals)", player.Name, match.id, payout.currency)
	if ServerRole.IsMatchServer() then
		Loader.MatchServerService:SendHomeNow(player)
	else
		RoundState:FireClient(player, lobbyPayload(match.id))
	end
	return true
end

function RoundService:LeaveEnding(players: { Player }): boolean
	local leaving: { Player } = {}
	for _, player in players do
		local match = matchOfPlayer[player]
		if match and match.phase == "Ending" then
			matchOfPlayer[player] = nil
			player:SetAttribute(IN_MATCH_ATTRIBUTE, nil)
			player:SetAttribute(CONTROLLED_ATTRIBUTE, nil)
			player:SetAttribute(CAN_TAKE_OVER_ATTRIBUTE, nil)
			table.insert(leaving, player)
			if not ServerRole.IsMatchServer() then
				RoundState:FireClient(player, lobbyPayload(match.id))
			end
		end
	end
	if #leaving > 0 and ServerRole.IsMatchServer() then
		Loader.MatchServerService:SendHome(leaving)
	end
	return #leaving > 0
end

local function anyoneOnResults(match: Match): boolean
	for player in match.players do
		if matchOfPlayer[player] == match and player.Parent then
			return true
		end
	end
	return false
end

function RoundService:_close(match: Match, silent: boolean?)
	matches[match.id] = nil
	testRanges[match.id] = nil
	for player in match.players do
		if matchOfPlayer[player] == match then
			matchOfPlayer[player] = nil
			player:SetAttribute(IN_MATCH_ATTRIBUTE, nil)
			player:SetAttribute(CONTROLLED_ATTRIBUTE, nil)
			player:SetAttribute(CAN_TAKE_OVER_ATTRIBUTE, nil)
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
	for player in match.players do
		GameEvents.PlayerJoinedRound:Fire(player, match.id)
	end
	GameEvents.RoundStarted:Fire(match.id, self:GetPlayers(match.id))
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

-- True once match `matchId`'s Active round has a result, so the shot that settled it can play out before it ends.
function RoundService:IsDecided(matchId: number): boolean
	local match = matches[matchId]
	return match ~= nil and match.phase == "Active" and verdict(match) ~= nil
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

	setPhase(match, "Ending", RoundConfig.Phases.Ending + RoundConfig.Phases.EndingChoice)
	for player in match.players do
		player:SetAttribute(IN_MATCH_ATTRIBUTE, nil)
		player:SetAttribute(CONTROLLED_ATTRIBUTE, nil)
		player:SetAttribute(CAN_TAKE_OVER_ATTRIBUTE, nil)
	end
	local winnerUserId = if winner then winner.UserId else winnerId
	-- A practice duel against the training bot reports nobody as the winner to rewards, quests or streaks; the
	-- result screen still names who actually won. Bots filling a real match change nothing: it counts in full.
	if unscored(match) then
		winner = nil
	end
	for player, entry in match.players do
		if player.Parent and matchOfPlayer[player] == match then
			local teamWon = if GameModes.IsTeams(match.mode)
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
		-- Once every player has left, nobody is watching the bots play on.
		if countHumans(match, "Alive") == 0 and countHumans(match, "Dead") == 0 then
			RoundService:EndRound(match.id, "Abandoned", nil)
			return
		end
		-- The shot that settles the round plays out (its blasts and the death explosion) before the round ends.
		local turns = Loader.TurnService
		if turns and turns:IsResolving(match.id) then
			return
		end
		local result = verdict(match)
		if result then
			RoundService:EndRound(match.id, result.outcome, result.winner, result.winnerTeam, result.winnerId)
		end
		return
	end

	if match.phase == "Ending" and (TimerKit.IsDone(match.timer) or not anyoneOnResults(match)) then
		self:_close(match)
	end
end

function RoundService:Init() end

function RoundService:Start()
	PacketGuard.connect(RequestRoundState, "RequestRoundState", 1, function(player)
		local match = matchOfPlayer[player]
		RoundState:FireClient(player, if match then statePayload(match) else lobbyPayload())
	end)

	LeaveMatch.OnServerEvent:Connect(function(player)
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
	-- opponent disconnects never resolves.
	Players.PlayerRemoving:Connect(function(player)
		tookOver[player] = nil
		local match = matchOfPlayer[player]
		if not match then
			return
		end
		self:Drop(player, "Disconnected")
		if match.phase == "Ending" then
			match.players[player] = nil
			matchOfPlayer[player] = nil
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
