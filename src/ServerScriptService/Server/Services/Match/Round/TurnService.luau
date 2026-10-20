--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local BlastOps = require("@game/ServerScriptService/Modules/Weapons/BlastOps")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")
local ShotPlan = require("@game/ServerScriptService/Modules/Weapons/ShotPlan")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local BotConfig = require("@game/ReplicatedStorage/Shared/Config/Match/BotConfig")
local DraftConfig = require("@game/ReplicatedStorage/Shared/Config/Match/DraftConfig")
local FirstMatchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FirstMatchConfig")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local TimerKit = require("@game/ReplicatedStorage/Shared/Util/Core/TimerKit")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

local TurnState = Packet("TurnState")
local Notify = Packet("Notify")
local FireShot = Packet("FireShot")
local ShotFiredPacket = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local ShotResult = Packet("ShotResult")
local TeamLocks = Packet("TeamLocks")

local TICK_SECONDS = 0.25
local ARMOR_REFRESHED_TEXT = "ARMOR REFRESHED!"
local DAMAGE_UP_TEXT = "DAMAGE UP! Every hit now deals x%.1f"
local TEAM_HARM_WARN_TEXT = "Careful! You keep hitting your team."
local TEAM_HARM_PUNISH_TEXT = "Your hits on teammates now hurt YOU instead!"
local TEAM_PROTECTED_TEXT = "%s's shots can't hurt you anymore."
local FRIENDLY_FIRE = RoundConfig.FriendlyFire
local TEAM_TURNS = RoundConfig.TeamTurns
-- Practice kinds that keep one tank at a time: bot practice, the Campaign and Daily Challenges, solo training and the
-- first match. Real team matches and custom team games take team turns.
local SINGLE_TURN_KINDS: { [string]: boolean } = { Solo = true, Bot = true, First = true, Stage = true }
-- /ko's blast: small enough to spare a neighbour, so only the knocked-out tank is hit.
local KNOCK_OUT_RADIUS = 6

type ShotInfo = { userId: number, weaponId: string, damageMul: number, blasts: number }
-- ArenaService.Tank; a bot's tank has no player.
type Tank = any

-- One match's turns. Every match in this server has its own.
type Turns = {
	matchId: number,
	order: { Tank },
	lastIndex: number,
	current: Tank?,
	timer: TimerKit.Timer,
	preGame: TimerKit.Timer?,
	-- The first match holds its first turn while the new player claims their starter rolls.
	holding: boolean,
	turnsTaken: { [Tank]: number },
	-- A round is every living tank taking one turn; it ends when a tank comes up a second time.
	round: number,
	roundTanks: { [Tank]: boolean },
	turnNumber: number,
	wind: number,
	resolving: boolean,
	-- Bumped whenever a shot's replay must stop (the match ended).
	token: number,
	-- Uneven teams take turns side by side (A, B, A, B), each side cycling through its own living tanks, so the
	-- smaller side repeats its tanks; nil for FFA and even teams, which go round `order`.
	sides: { { tanks: { Tank }, cursor: number } }?,
	lastSide: number,
	-- The smaller side of uneven teams, whose kills earn armor back.
	heroTeam: number?,
	-- Sudden Death (RoundConfig.SuddenDeath) has begun: armor stays gone and hits deal more.
	suddenDeath: boolean,
	-- The tank whose turn waits while a round-start airdrop lands (`holding` is set meanwhile).
	waiting: Tank?,
	-- Each player's hits on their own teammates this match (RoundConfig.FriendlyFire).
	teamHarm: { [Tank]: TeamHarm },
	-- Team turns (RoundConfig.TeamTurns): the side whose turn it is, and the shots its tanks locked in, in order.
	teamTurns: boolean,
	squad: { Tank }?,
	locks: { Lock },
}
type Lock = { tank: Tank, weapon: WeaponConfig.Weapon }
type TeamHarm = { damage: number, kills: number, warned: boolean, punished: boolean }

local TurnService = {}

local log = Log.new("TurnService")
local turnsOf: { [number]: Turns } = {}
-- A finished match's last turn number, kept until the match closes so round-end readers still see it.
local finalTurn: { [number]: number } = {}
-- Each tank's turn count once a match's turns stop, kept until it closes (a stage scores it on the results).
local finalTaken: { [number]: { [Tank]: number } } = {}
local idleTurns: { [Player]: number } = {}

local function fire(turns: Turns, packet: any, data: any)
	Loader.RoundService:Fire(turns.matchId, packet, data)
end

local function tanksOf(turns: Turns): { Tank }
	return Loader.ArenaService:Tanks(turns.matchId)
end

local function isTeams(turns: Turns): boolean
	return GameModes.IsTeams(Loader.RoundService:GetMode(turns.matchId))
end

local function isAlive(tank: Tank?): boolean
	if tank == nil or not tank.alive then
		return false
	end
	local player: Player? = tank.player
	if player == nil then
		return tank.bot == true
	end
	return player.Parent ~= nil and Loader.RoundService:IsInRound(player)
end

local function nextOnSide(side: { tanks: { Tank }, cursor: number }): Tank?
	local count = #side.tanks
	for offset = 1, count do
		local index = (side.cursor + offset - 1) % count + 1
		if isAlive(side.tanks[index]) then
			side.cursor = index
			return side.tanks[index]
		end
	end
	return nil
end

local function nextTank(turns: Turns): Tank?
	local sides = turns.sides
	if sides then
		for offset = 1, #sides do
			local index = (turns.lastSide + offset - 1) % #sides + 1
			local tank = nextOnSide(sides[index])
			if tank then
				turns.lastSide = index
				return tank
			end
		end
		return nil
	end
	local count = #turns.order
	for offset = 1, count do
		local index = (turns.lastIndex + offset - 1) % count + 1
		local candidate = turns.order[index]
		if isAlive(candidate) then
			turns.lastIndex = index
			return candidate
		end
	end
	return nil
end

local function healthLeader(turns: Turns): (Tank?, boolean)
	local best: Tank? = nil
	local bestHealth = -1
	local tied = false
	for _, tank in tanksOf(turns) do
		if tank.alive then
			if tank.health > bestHealth then
				best, bestHealth, tied = tank, tank.health, false
			elseif tank.health == bestHealth then
				tied = true
			end
		end
	end
	return best, tied
end

local function teamHealthLeader(turns: Turns): (number?, boolean)
	local totals: { [number]: number } = {}
	for _, tank in tanksOf(turns) do
		if tank.alive then
			totals[tank.team] = (totals[tank.team] or 0) + tank.health
		end
	end
	local best: number? = nil
	local bestHealth = -1
	local tied = false
	for team, health in totals do
		if health > bestHealth then
			best, bestHealth, tied = team, health, false
		elseif health == bestHealth then
			tied = true
		end
	end
	return best, tied
end

local function firstAliveOnTeam(turns: Turns, team: number): Player?
	for _, tank in tanksOf(turns) do
		if tank.alive and tank.team == team then
			return tank.player
		end
	end
	return nil
end

-- EndRound fires RoundEnded at once, which stops this match's turns.
local function endByHealth(turns: Turns)
	local RoundService = Loader.RoundService
	local matchId = turns.matchId
	if isTeams(turns) then
		local team, tied = teamHealthLeader(turns)
		if team and not tied then
			RoundService:EndRound(matchId, "Won", firstAliveOnTeam(turns, team), team)
		else
			RoundService:EndRound(matchId, "Draw", nil, nil)
		end
		return
	end
	local leader, tied = healthLeader(turns)
	if leader and not tied then
		RoundService:EndRound(matchId, "Won", leader.player, nil, leader.userId)
	else
		RoundService:EndRound(matchId, "Draw", nil)
	end
end

-- From RoundConfig.SuddenDeath.Round on, armor is stripped for good, every hit deals more and no airdrop comes; the
-- turn state carries it, so clients play the banner.
-- The damage multiplier Sudden Death puts on every hit this round (1 before it), rising each round from RampRound.
local function suddenMul(turns: Turns): number
	local sudden = RoundConfig.SuddenDeath
	if not turns.suddenDeath then
		return 1
	end
	return sudden.DamageMul + math.max(0, turns.round - sudden.RampRound + 1) * sudden.RampPerRound
end

local function announceRamp(turns: Turns)
	if turns.suddenDeath and turns.round >= RoundConfig.SuddenDeath.RampRound then
		fire(turns, Notify, { text = string.format(DAMAGE_UP_TEXT, suddenMul(turns)), kind = "warn" })
	end
end

local function startSuddenDeath(turns: Turns, forced: boolean?)
	local sudden = RoundConfig.SuddenDeath
	local practice = Loader.RoundService:PracticeKind(turns.matchId)
	local exempt = practice == "First" or practice == "Solo" or Loader.RoundService:IsTestRange(turns.matchId)
	if turns.suddenDeath or not (forced or (turns.round == sudden.Round and not exempt)) then
		return
	end
	turns.suddenDeath = true
	if sudden.StripArmor then
		for _, tank in tanksOf(turns) do
			if tank.alive and tank.armor > 0 then
				tank.armor = 0
				Loader.ArenaService:SendTank(tank)
			end
		end
	end
	log:Info("match %d: sudden death from round %d", turns.matchId, turns.round)
end

-- Every ArmorRefreshRounds full rounds every tank's armor is back to full, and everyone is told. A stage's
-- `armorRegen` makes it come that many times as often. Never in Sudden Death.
local function refreshArmor(turns: Turns)
	local stage: any = Loader.RoundService:Stage(turns.matchId)
	local often = if stage and type(stage.armorRegen) == "number" and stage.armorRegen > 0 then stage.armorRegen else 1
	local every = math.max(1, math.round(TankConfig.ArmorRefreshRounds / often))
	if turns.suddenDeath or turns.round <= 1 or (turns.round - 1) % every ~= 0 then
		return
	end
	local refilled = false
	for _, tank in tanksOf(turns) do
		if tank.alive and tank.armor < tank.maxArmor then
			tank.armor = tank.maxArmor
			Loader.ArenaService:SendTank(tank)
			refilled = true
		end
	end
	if refilled then
		fire(turns, Notify, { text = ARMOR_REFRESHED_TEXT, kind = "success" })
	end
end

-- Turns the new player has started in their first match, this one included: the first flies in still air and the
-- second is the wind lesson.
local function firstMatchShots(turns: Turns): number
	for _, tank in tanksOf(turns) do
		if tank.player then
			return turns.turnsTaken[tank] or 0
		end
	end
	return 0
end

-- Wind drifts a little from turn to turn so a player can read the trend, with the odd gust that rerolls it outright.
local function nextWind(turns: Turns, scale: number): number
	local limit = ArenaConfig.WindMax * scale
	local roll = math.random() * 2 - 1
	local raw = if turns.turnNumber <= 1 or math.random() < ArenaConfig.WindGustChance
		then roll * limit
		else turns.wind + roll * ArenaConfig.WindShift * scale
	return math.round(math.clamp(raw, -limit, limit))
end

local function playerLevel(player: Player): number
	return (PlayerLevel.FromXp(tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0))
end

-- The share of the usual wind this match blows with (ArenaConfig.WindMinLevel).
local function windScale(turns: Turns): number
	local stage = Loader.RoundService:Stage(turns.matchId)
	if stage and stage.wind then
		return stage.wind
	end
	if table.find(ArenaConfig.WindyMapStyles, Loader.RoundService:MapStyle(turns.matchId) or "") then
		return 1
	end
	for _, tank in tanksOf(turns) do
		local player = tank.player
		if player and playerLevel(player) < ArenaConfig.WindMinLevel then
			return 0
		end
	end
	return 1
end

local beginTurn: (turns: Turns) -> ()

-- Between rounds an airdrop lands before anyone's turn runs: nobody drives or aims, no clock ticks, then `tank` goes.
local function holdForAirdrop(turns: Turns, tank: Tank, seconds: number)
	turns.holding = true
	turns.waiting = tank
	turns.current = nil
	Loader.ArenaService:SetActive(turns.matchId, nil)
	local timer = TimerKit.Start(seconds)
	fire(turns, TurnState, {
		userId = 0,
		airdrop = true,
		startedAt = timer.startedAt,
		duration = timer.duration,
		wind = turns.wind,
		turnNumber = turns.turnNumber,
		suddenDeath = turns.suddenDeath,
	})
	task.delay(seconds, function()
		if turnsOf[turns.matchId] ~= turns or turns.waiting ~= tank then
			return
		end
		turns.holding = false
		beginTurn(turns)
	end)
end

local function sendTurn(turns: Turns, tank: Tank)
	fire(turns, TurnState, {
		userId = tank.userId,
		startedAt = turns.timer.startedAt,
		duration = turns.timer.duration,
		wind = turns.wind,
		turnNumber = turns.turnNumber,
		suddenDeath = turns.suddenDeath,
	})
end

local function lockOf(turns: Turns, tank: Tank): Lock?
	for _, lock in turns.locks do
		if lock.tank == tank then
			return lock
		end
	end
	return nil
end

-- Every living tank of the side whose turn it is has locked in its shot.
local function allLocked(turns: Turns): boolean
	for _, tank in (turns.squad or {}) :: { Tank } do
		if isAlive(tank) and not lockOf(turns, tank) then
			return false
		end
	end
	return true
end

local function sendSquadTurn(turns: Turns)
	local squad: { Tank } = turns.squad or {}
	local ids = {}
	for _, tank in squad do
		table.insert(ids, tank.userId)
	end
	fire(turns, TurnState, {
		userId = if squad[1] then squad[1].userId else 0,
		userIds = ids,
		team = if squad[1] then squad[1].team else 0,
		startedAt = turns.timer.startedAt,
		duration = turns.timer.duration,
		wind = turns.wind,
		turnNumber = turns.turnNumber,
		suddenDeath = turns.suddenDeath,
	})
end

local function sendLocks(turns: Turns)
	local locked = {}
	for _, lock in turns.locks do
		table.insert(locked, lock.tank.userId)
	end
	fire(turns, TeamLocks, { turnNumber = turns.turnNumber, locked = locked })
end

-- The next side with a tank alive, round the sides in order; nil when none is left.
local function nextSide(turns: Turns): number?
	local sides = turns.sides or {}
	for offset = 1, #sides do
		local index = (turns.lastSide + offset - 1) % #sides + 1
		for _, tank in sides[index].tanks do
			if isAlive(tank) then
				turns.lastSide = index
				return tank.team
			end
		end
	end
	return nil
end

-- A team turn: the whole side drives, aims and locks in at once; the shots fire once all are in (resolveSquad).
local function beginSquadTurn(turns: Turns, waiting: Tank?)
	local team = if waiting and isAlive(waiting) then waiting.team else nextSide(turns)
	if not team then
		return
	end
	local squad = {}
	for _, tank in tanksOf(turns) do
		if tank.team == team and isAlive(tank) then
			table.insert(squad, tank)
		end
	end
	if #squad == 0 then
		return
	end
	if turns.turnNumber >= RoundConfig.Turn.MaxRoundsPerPlayer * #(turns.sides or {}) then
		endByHealth(turns)
		return
	end
	local newRound = turns.round == 0
	for _, tank in squad do
		newRound = newRound or turns.roundTanks[tank] == true
	end
	if newRound then
		turns.round += 1
		table.clear(turns.roundTanks)
		startSuddenDeath(turns)
		announceRamp(turns)
		local hold = Loader.FieldService:BeginRound(turns.matchId, turns.round, not turns.suddenDeath)
		refreshArmor(turns)
		if hold > 0 then
			holdForAirdrop(turns, squad[1], hold)
			return
		end
	end
	for _, tank in squad do
		turns.roundTanks[tank] = true
		local taken = turns.turnsTaken[tank] or 0
		turns.turnsTaken[tank] = taken + 1
		if taken > 0 and taken % DraftConfig.TurnsPerHand == 0 then
			Loader.DraftService:Deal(tank)
		end
		Loader.ArenaService:SendTank(tank)
	end
	turns.turnNumber += 1
	turns.current = squad[1]
	turns.squad = squad
	table.clear(turns.locks)
	turns.wind = nextWind(turns, windScale(turns))
	turns.timer = TimerKit.Start(TEAM_TURNS.Seconds)
	Loader.ArenaService:SetSquad(turns.matchId, squad)
	sendSquadTurn(turns)
	sendLocks(turns)
	for _, tank in squad do
		if tank.player then
			GameEvents.TurnStarted:Fire(tank.player, turns.turnNumber)
		elseif Loader.BotService then
			task.spawn(Loader.BotService.PlayTurn, Loader.BotService, tank, turns.turnNumber)
		end
	end
end

function beginTurn(turns: Turns)
	-- A settled round (its last enemy just left) ends on RoundService's next tick; the survivor gets no turn first.
	if turnsOf[turns.matchId] ~= turns or Loader.RoundService:IsDecided(turns.matchId) then
		return
	end
	local waiting = turns.waiting
	turns.waiting = nil
	if waiting then
		turns.holding = false
	end
	if turns.teamTurns then
		beginSquadTurn(turns, waiting)
		return
	end
	local tank = if waiting and isAlive(waiting) then waiting else nextTank(turns)
	if not tank then
		return
	end

	if turns.turnNumber >= RoundConfig.Turn.MaxRoundsPerPlayer * #turns.order then
		endByHealth(turns)
		return
	end

	if turns.round == 0 or turns.roundTanks[tank] then
		turns.round += 1
		table.clear(turns.roundTanks)
		startSuddenDeath(turns)
		announceRamp(turns)
		local hold = Loader.FieldService:BeginRound(turns.matchId, turns.round, not turns.suddenDeath)
		refreshArmor(turns)
		if hold > 0 then
			holdForAirdrop(turns, tank, hold)
			return
		end
	end
	turns.roundTanks[tank] = true

	local taken = turns.turnsTaken[tank] or 0
	turns.turnsTaken[tank] = taken + 1
	local testRange = Loader.RoundService:IsTestRange(turns.matchId)
	if taken > 0 and taken % DraftConfig.TurnsPerHand == 0 and not testRange then
		Loader.DraftService:Deal(tank)
	end
	if testRange and tank.player then
		for id, weapon in WeaponConfig.Weapons do
			if weapon.ammo ~= nil then
				tank.ammo[id] = BotConfig.TestRange.Ammo
				tank.unlocked[id] = true
			end
		end
		Loader.ArenaService:SendTank(tank)
	end

	turns.turnNumber += 1
	turns.current = tank
	local practice = Loader.RoundService:PracticeKind(turns.matchId)
	local scale = windScale(turns)
	local shots = if practice == "First" then firstMatchShots(turns) else nil
	if scale == 0 or (shots and shots <= 1) then
		turns.wind = 0
	elseif shots == 2 then
		-- The wind lesson: a breeze plain enough to see on the gauge and in the ring, the same until it is taken.
		local lesson = FirstMatchConfig.LessonWind
		turns.wind = if turns.wind ~= 0 then turns.wind else lesson * (if math.random() < 0.5 then -1 else 1)
	else
		turns.wind = nextWind(turns, if practice == "First" then FirstMatchConfig.WindScale else scale)
	end
	local seconds = if taken == 0 then RoundConfig.Turn.FirstTurnSeconds else RoundConfig.Turn.Seconds
	-- A new player reading the first match's hints never runs out of time.
	if tank.player and practice == "First" then
		seconds = FirstMatchConfig.TurnSeconds
	elseif tank.player and (practice == "Bot" or practice == "Stage" or practice == "Solo") then
		seconds = RoundConfig.Turn.PracticeSeconds
	end
	if testRange then
		seconds = if tank.player then BotConfig.TestRange.TurnSeconds else 0
	end
	turns.timer = TimerKit.Start(seconds)
	Loader.ArenaService:SendTank(tank)
	Loader.ArenaService:SetActive(turns.matchId, tank)
	sendTurn(turns, tank)
	if tank.player then
		GameEvents.TurnStarted:Fire(tank.player, turns.turnNumber)
	elseif Loader.BotService and not testRange then
		task.spawn(Loader.BotService.PlayTurn, Loader.BotService, tank, turns.turnNumber)
	end
end

local function simTanks(turns: Turns): { PlanCore.SimTank }
	local list = {}
	local botPad = if Loader.RoundService:Stage(turns.matchId) then StageConfig.BotHitboxPad else nil
	for _, tank in tanksOf(turns) do
		table.insert(list, {
			userId = tank.userId,
			team = tank.team,
			x = tank.x,
			y = tank.y,
			health = tank.health,
			armor = tank.armor,
			alive = tank.alive,
			pad = (if tank.bot then botPad or 0 else 0) + (tank.hitPad or 0),
			hitPad = tank.hitPad,
		})
	end
	return list
end

local function blastCount(plan: PlanCore.Plan): number
	local count = 0
	for _, op in plan.ops do
		if op.blast then
			count += 1
		end
	end
	return count
end

local function applyPull(turns: Turns, pull: BlastOps.Pull)
	local ArenaService = Loader.ArenaService
	for _, tank in BlastOps.ApplyPull(ArenaService:Heights(turns.matchId), tanksOf(turns) :: any, pull) do
		ArenaService:SendTank(tank :: any)
	end
end

-- The new player always wins against the Rookie Bot: in the first match nothing hurts them (whatever the bot's aimed
-- miss still grazes is undone, and so is a shot of their own that lands on themselves). Each player tank's state
-- before the blast.
local function spareFromRookie(turns: Turns): { [Tank]: { health: number, armor: number } }
	local spared = {}
	if Loader.RoundService:PracticeKind(turns.matchId) ~= "First" then
		return spared
	end
	for _, tank in tanksOf(turns) do
		if tank.player then
			spared[tank] = { health = tank.health, armor = tank.armor }
		end
	end
	return spared
end

-- Bots and stand-ins are never punished: only a player can grief their team on purpose.
local function noteTeamHarm(turns: Turns, shooter: Tank, damage: number, killed: boolean)
	local player: Player? = shooter.player
	if not player then
		return
	end
	local harm = turns.teamHarm[shooter]
	if not harm then
		harm = { damage = 0, kills = 0, warned = false, punished = false }
		turns.teamHarm[shooter] = harm
	end
	harm.damage += damage
	harm.kills += if killed then 1 else 0
	if harm.punished then
		return
	end
	if harm.damage >= FRIENDLY_FIRE.PunishDamage or harm.kills >= FRIENDLY_FIRE.TeamKills then
		harm.punished = true
		Notify:FireClient(player, { text = TEAM_HARM_PUNISH_TEXT, kind = "error" })
		for _, tank in tanksOf(turns) do
			if tank.player and tank ~= shooter and tank.team == shooter.team then
				Notify:FireClient(tank.player, { text = string.format(TEAM_PROTECTED_TEXT, player.DisplayName), kind = "info" })
			end
		end
		log:Info("match %d: %s punished for team damage (%d, %d kills)", turns.matchId, player.Name, harm.damage, harm.kills)
	elseif not harm.warned and harm.damage >= FRIENDLY_FIRE.WarnDamage then
		harm.warned = true
		Notify:FireClient(player, { text = TEAM_HARM_WARN_TEXT, kind = "warn" })
	end
end

local function applyBlast(turns: Turns, shooter: Tank, shot: ShotInfo, blast: BlastOps.Blast, index: number)
	local ArenaService = Loader.ArenaService
	local RoundService = Loader.RoundService
	local heights = ArenaService:Heights(turns.matchId)
	local spared = spareFromRookie(turns)
	local first, last, hits = BlastOps.Apply(heights, tanksOf(turns) :: any, blast, shot.damageMul)
	if next(spared) then
		local kept = {}
		for _, hit in hits do
			local saved = spared[hit.tank :: any]
			local tank = hit.tank :: any
			if not saved then
				table.insert(kept, hit)
			else
				tank.health, tank.armor, tank.alive = saved.health, saved.armor, true
			end
		end
		hits = kept
	end
	local slice = {}
	if first and last then
		table.move(heights, first, last, 1, slice)
	end

	local teams = isTeams(turns)
	-- A shooter who left while their shot was in the air is credited with nothing it does.
	local shooterPlayer: Player? = shooter.player
	local attacker: Player? = if shooterPlayer
			and shooterPlayer.Parent
			and RoundService:GetStatus(shooterPlayer, turns.matchId) ~= "Left"
		then shooterPlayer
		else nil
	local rows = {}
	for _, hit in hits do
		local tank = hit.tank :: any
		table.insert(rows, { userId = tank.userId, damage = hit.damage, health = tank.health })
		local teammate = teams and tank.team == shooter.team
		-- Momentum: the outnumbered side wins armor back for every enemy it destroys (never in Sudden Death).
		local heroKill = hit.killed and not teammate and tank ~= shooter and shooter.alive
			and turns.heroTeam ~= nil and shooter.team == turns.heroTeam and not turns.suddenDeath
		if heroKill then
			shooter.armor = math.min(shooter.maxArmor, shooter.armor + TankConfig.KillArmor)
		end
		if blast.frost and tank ~= shooter and not teammate then
			tank.frostMul = blast.frost
		end
		-- A bot victim travels as its stand-in, so players earn damage, kills and weapon XP on bots as on players.
		-- A bot is never passed as the attacker (rewards and quests credit only Players); TankHit carries every hit
		-- by user id for the scoreboard.
		local victim: any = tank.player or RoundService:BotProxy(tank.userId)
		local friendly = tank == shooter or teammate
		if teammate and tank ~= shooter then
			noteTeamHarm(turns, shooter, hit.damage, hit.killed)
		end
		GameEvents.TankHit:Fire(tank.userId, if friendly then nil else shooter.userId, hit.damage, hit.killed == true)
		if victim then
			GameEvents.TankDamaged:Fire(victim, attacker, hit.damage)
			if attacker and not friendly then
				GameEvents.WeaponDamage:Fire(attacker, shot.weaponId, hit.damage, hit.killed == true)
			end
			if hit.killed then
				GameEvents.TankDestroyed:Fire(victim, if friendly then nil else attacker)
			end
		end
	end

	fire(turns, BlastResolved, {
		x = blast.x,
		y = blast.y,
		crater = blast.crater,
		radius = blast.radius,
		first = first,
		last = last,
		slice = slice,
		land = if first and last then Terrain.SliceLand(heights, first, last) else nil,
		hits = rows,
		tanks = ArenaService:Views(turns.matchId),
		userId = shot.userId,
		weaponId = shot.weaponId,
		index = index,
		count = shot.blasts,
		final = index >= shot.blasts,
		shape = blast.shape,
		mound = blast.effect == "Mound" or nil,
		fx = blast.fx,
	})
end

local function repair(turns: Turns, heal: { userId: number, fraction: number })
	for _, tank in tanksOf(turns) do
		if tank.userId == heal.userId and tank.alive then
			tank.health = math.min(tank.maxHealth, tank.health + math.floor(tank.maxHealth * heal.fraction))
			Loader.ArenaService:SendTank(tank)
			return
		end
	end
end

local function live(turns: Turns, shotToken: number): boolean
	return turnsOf[turns.matchId] == turns and shotToken == turns.token
end

local function finishTurn(turns: Turns, shotToken: number)
	if not live(turns, shotToken) then
		return
	end
	turns.resolving = false
	-- A stage waiting on its player's CONTINUE? runs no turns until they respawn (Resume) or give up.
	if Loader.RoundService:AwaitsRespawn(turns.matchId) then
		return
	end
	beginTurn(turns)
end

-- Plays one step of a planned shot on the real arena; returns the shot's blast count so far. Errors are contained so a
-- bad blast can never stall the round.
local function runOp(turns: Turns, shooter: Tank, shot: ShotInfo, op: PlanCore.Op, index: number): number
	local ok, err = pcall(function()
		if op.pickup then
			Loader.FieldService:Collect(turns.matchId, op.pickup, shooter)
		end
		if op.repair then
			repair(turns, op.repair)
		end
		if op.pull then
			applyPull(turns, op.pull)
		elseif op.blast then
			index += 1
			applyBlast(turns, shooter, shot, op.blast, index)
			Loader.FieldService:Settle(turns.matchId)
		end
	end)
	if not ok then
		log:Error("match %d shot step failed: %s", turns.matchId, tostring(err))
	end
	return index
end

-- Replays the planned timeline on the real arena.
local function replay(turns: Turns, shooter: Tank, shot: ShotInfo, plan: PlanCore.Plan, shotToken: number)
	local started = os.clock()
	local index = 0
	for _, op in plan.ops do
		local wait = op.at - (os.clock() - started)
		if wait > 0 then
			task.wait(wait)
		end
		if not live(turns, shotToken) then
			return
		end
		index = runOp(turns, shooter, shot, op, index)
	end
	local settled = Loader.RoundService:IsDecided(turns.matchId)
	task.wait(RoundConfig.Turn.ResolveSeconds + (if settled then RoundConfig.Turn.FinalBlowSeconds else 0))
	finishTurn(turns, shotToken)
end

local function projectilesPayload(plan: PlanCore.Plan): { { [string]: any } }
	local list = {}
	for _, projectile in plan.projectiles do
		table.insert(list, {
			samples = projectile.samples,
			flightSeconds = projectile.flightSeconds,
			delay = projectile.delay,
			kind = projectile.kind,
			variant = projectile.variant,
		})
	end
	return list
end

local function friendlyShares(turns: Turns?, shooter: Tank, teams: boolean): ({ [number]: number }?, number?)
	if not turns or not teams then
		return nil, nil
	end
	local harm = turns.teamHarm[shooter]
	local punished = harm ~= nil and harm.punished
	local shares = {}
	for _, tank in tanksOf(turns) do
		if tank ~= shooter and tank.team == shooter.team then
			shares[tank.userId] = if punished then 0 else FRIENDLY_FIRE.DamageMul
		end
	end
	return shares, if punished then FRIENDLY_FIRE.DamageMul else nil
end

local function planInput(tank: Tank, weapon: WeaponConfig.Weapon, angle: number, power: number): PlanCore.Input
	local turns = turnsOf[tank.matchId]
	local level = tank.weaponLevels[weapon.id] or 1
	local leveled, damageMul, blastMul = WeaponLevel.Apply(weapon, level)
	local sudden = if turns then suddenMul(turns) else 1
	local teams = GameModes.IsTeams(Loader.RoundService:GetMode(tank.matchId))
	local friendly, reflect = friendlyShares(turns, tank, teams)
	return {
		weapon = leveled,
		heights = Loader.ArenaService:Heights(tank.matchId),
		tanks = if turns then simTanks(turns) else {},
		wind = if turns then turns.wind else 0,
		shooterId = tank.userId,
		shooterTeam = tank.team,
		teams = teams,
		angle = angle,
		power = power,
		originX = tank.x,
		-- Fire from the turret, where clients draw the barrel, not from the ground under the tracks.
		originY = tank.y + TankConfig.BodySize.Y * (tank.scale or 1),
		scale = tank.scale,
		blastMul = tank.blastMul * blastMul,
		damageMul = tank.damageMul * damageMul * sudden,
		friendly = friendly,
		reflect = reflect,
		field = Loader.FieldService:Objects(tank.matchId),
		level = level,
	}
end

-- Tells every client a shot has left the barrel and returns what its blasts need.
local function announceShot(
	turns: Turns,
	tank: Tank,
	weapon: WeaponConfig.Weapon,
	plan: PlanCore.Plan,
	input: PlanCore.Input
): ShotInfo
	local shot: ShotInfo = {
		userId = tank.userId,
		weaponId = weapon.id,
		damageMul = input.damageMul,
		blasts = blastCount(plan),
	}
	local lead = plan.projectiles[1]
	local leadSamples = if lead then lead.samples else {}
	local leadEnd = leadSamples[#leadSamples]
	fire(turns, ShotFiredPacket, {
		userId = tank.userId,
		weaponId = weapon.id,
		weaponLevel = tank.weaponLevels[weapon.id] or 1,
		weaponStars = tank.weaponStars[weapon.id] or 0,
		angle = tank.angle,
		power = tank.power,
		samples = leadSamples,
		flightSeconds = if lead then lead.flightSeconds else 0,
		impact = if leadEnd then { x = leadEnd[1], y = leadEnd[2] } else nil,
		projectiles = projectilesPayload(plan),
		duration = plan.duration,
		blasts = shot.blasts,
		ammo = tank.ammo,
	})
	local player: Player? = tank.player
	if player then
		GameEvents.ShotFired:Fire(player, weapon.id)
	end
	return shot
end

type ChainShot = { lock: Lock, plan: PlanCore.Plan, input: PlanCore.Input, launch: number }
type ChainStep = { at: number, order: number, shot: number, op: PlanCore.Op? }

-- Plans the locked-in shots in order, each against the ground and tanks the earlier ones leave behind. They fire one at
-- a time: each launches ShotPause after the previous shot has finished, so everyone watches one shell at a time.
local function planChain(turns: Turns, locks: { Lock }): { ChainShot }
	local heights = Terrain.Clone(Loader.ArenaService:Heights(turns.matchId))
	local sims = simTanks(turns)
	local simOf: { [number]: PlanCore.SimTank } = {}
	for _, sim in sims do
		simOf[sim.userId] = sim
	end
	local shots: { ChainShot } = {}
	local launch = 0
	for _, lock in locks do
		local sim = simOf[lock.tank.userId]
		if not sim or not sim.alive then
			continue
		end
		local input = planInput(lock.tank, lock.weapon, lock.tank.angle, lock.tank.power)
		input.heights = heights
		input.tanks = sims
		input.originX = sim.x
		input.originY = sim.y + TankConfig.BodySize.Y * (lock.tank.scale or 1)
		local plan = ShotPlan.Build(input)
		for _, op in plan.ops do
			if op.pull then
				BlastOps.ApplyPull(heights, sims :: any, op.pull)
			elseif op.blast then
				BlastOps.Apply(heights, sims :: any, op.blast, input.damageMul)
			end
		end
		table.insert(shots, { lock = lock, plan = plan, input = input, launch = launch })
		launch += plan.duration + TEAM_TURNS.ShotPause
	end
	return shots
end

-- Fires the side's locked-in shots as one quick chain, then hands the turn on once the last has settled.
local function runChain(turns: Turns, shots: { ChainShot }, shotToken: number)
	local steps: { ChainStep } = {}
	for index, chainShot in shots do
		table.insert(steps, { at = chainShot.launch, order = 0, shot = index, op = nil })
		for order, op in chainShot.plan.ops do
			table.insert(steps, { at = chainShot.launch + op.at, order = order, shot = index, op = op })
		end
	end
	table.sort(steps, function(a: ChainStep, b: ChainStep): boolean
		if a.at ~= b.at then
			return a.at < b.at
		end
		if a.shot ~= b.shot then
			return a.shot < b.shot
		end
		return a.order < b.order
	end)
	local infos: { [number]: ShotInfo } = {}
	local counts: { [number]: number } = {}
	local started = os.clock()
	for _, step in steps do
		local wait = step.at - (os.clock() - started)
		if wait > 0 then
			task.wait(wait)
		end
		if not live(turns, shotToken) then
			return
		end
		local chainShot = shots[step.shot]
		local tank = chainShot.lock.tank
		local op = step.op
		if not op then
			-- A tank destroyed by an earlier shot in the chain never fires.
			if tank.alive then
				infos[step.shot] = announceShot(turns, tank, chainShot.lock.weapon, chainShot.plan, chainShot.input)
				counts[step.shot] = 0
			end
		elseif infos[step.shot] then
			counts[step.shot] = runOp(turns, tank, infos[step.shot], op, counts[step.shot])
		end
	end
	local settled = Loader.RoundService:IsDecided(turns.matchId)
	task.wait(RoundConfig.Turn.ResolveSeconds + (if settled then RoundConfig.Turn.FinalBlowSeconds else 0))
	finishTurn(turns, shotToken)
end

-- The team turn is over: the side's shots fire (or, with none locked in, the next side goes).
-- Bots' shots go first in the chain, so a player's own shot is the one everybody ends on, not one lost in the middle.
local function botsFirst(locks: { Lock }): { Lock }
	local ordered: { Lock } = {}
	for _, lock in locks do
		if lock.tank.bot then
			table.insert(ordered, lock)
		end
	end
	for _, lock in locks do
		if not lock.tank.bot then
			table.insert(ordered, lock)
		end
	end
	return ordered
end

local function resolveSquad(turns: Turns)
	local locks = botsFirst(turns.locks)
	turns.squad = nil
	table.clear(turns.locks)
	turns.timer = TimerKit.Start(0)
	Loader.ArenaService:SetActive(turns.matchId, nil)
	if #locks == 0 then
		beginTurn(turns)
		return
	end
	turns.resolving = true
	task.spawn(runChain, turns, planChain(turns, locks), turns.token)
end

-- A tank on the side whose turn it is locks in its shot: the aim and weapon are fixed, it stops driving, and once the
-- whole side is in, the shots fire.
local function lockIn(turns: Turns, tank: Tank, weapon: WeaponConfig.Weapon, angle: number, power: number)
	tank.angle = math.clamp(angle, TankConfig.AngleMin, TankConfig.AngleMax)
	tank.power = math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
	tank.moveDir = 0
	if weapon.ammo ~= nil then
		tank.ammo[weapon.id] -= 1
	end
	table.insert(turns.locks, { tank = tank, weapon = weapon })
	local player: Player? = tank.player
	if player then
		idleTurns[player] = 0
	end
	Loader.ArenaService:Release(tank)
	Loader.ArenaService:SendTank(tank)
	sendLocks(turns)
	if allLocked(turns) then
		resolveSquad(turns)
	end
end

local function handleFire(player: Player, data: any)
	if type(data) ~= "table" then
		return
	end
	local angle, power = data.angle, data.power
	if type(angle) ~= "number" or type(power) ~= "number" or angle ~= angle or power ~= power then
		return
	end
	local ok, reason = TurnService:Fire(Loader.ArenaService:TankOf(player), data.weaponId, angle, power)
	ShotResult:FireClient(player, if ok then { ok = true } else { ok = false, reason = reason })
end

-- A player who let their turn run out; enough in a row drops them from the round.
local function noteIdle(turns: Turns, player: Player)
	local idle = (idleTurns[player] or 0) + 1
	idleTurns[player] = idle
	local studio = Loader.StudioTestService
	local learning = Loader.RoundService:PracticeKind(turns.matchId) == "First"
		or Loader.RoundService:IsTestRange(turns.matchId)
	if idle >= RoundConfig.Turn.MaxIdleTurns and not learning and not (studio and studio:NeverDropIdle()) then
		log:Info("%s dropped after %d idle turns", player.Name, idle)
		Loader.RoundService:Drop(player, "Idle")
	end
end

-- A team turn fires as soon as every living tank on the side is in, or when the clock runs out (anyone not in skips).
local function tickSquad(turns: Turns)
	local anyAlive = false
	for _, tank in (turns.squad or {}) :: { Tank } do
		anyAlive = anyAlive or isAlive(tank)
	end
	if not anyAlive then
		turns.squad = nil
		table.clear(turns.locks)
		Loader.ArenaService:SetActive(turns.matchId, nil)
		beginTurn(turns)
		return
	end
	if allLocked(turns) then
		resolveSquad(turns)
		return
	end
	if not TimerKit.IsDone(turns.timer) then
		return
	end
	for _, tank in (turns.squad or {}) :: { Tank } do
		local player: Player? = tank.player
		if player and isAlive(tank) and not lockOf(turns, tank) then
			noteIdle(turns, player)
		end
	end
	resolveSquad(turns)
end

local function tickMatch(turns: Turns)
	if turns.resolving or turns.holding or Loader.RoundService:AwaitsRespawn(turns.matchId) then
		return
	end
	local ArenaService = Loader.ArenaService
	local preGame = turns.preGame
	if preGame then
		if not TimerKit.IsDone(preGame) then
			return
		end
		turns.preGame = nil
		ArenaService:SetFreeMove(turns.matchId, false)
	end
	if turns.squad then
		tickSquad(turns)
		return
	end
	if not isAlive(turns.current) then
		turns.current = nil
		beginTurn(turns)
		return
	end
	if not TimerKit.IsDone(turns.timer) then
		return
	end

	local player: Player? = (turns.current :: Tank).player
	ArenaService:SetActive(turns.matchId, nil)
	turns.current = nil
	if player then
		noteIdle(turns, player)
	end
	beginTurn(turns)
end

-- With bots in the match a real player opens it, so nobody sits watching bots shoot before they get a go.
local function playerGoesFirst(turns: Turns)
	local hasBot = false
	for _, tank in turns.order do
		if tank.player == nil then
			hasBot = true
		end
	end
	if not hasBot then
		return
	end
	if turns.sides then
		for sideIndex, side in turns.sides do
			for tankIndex, tank in side.tanks do
				if tank.player then
					turns.lastSide = sideIndex - 1
					side.cursor = tankIndex - 1
					return
				end
			end
		end
		return
	end
	for index, tank in turns.order do
		if tank.player then
			turns.lastIndex = index - 1
			return
		end
	end
end

local function startTurns(matchId: number)
	local RoundService = Loader.RoundService
	-- Taken from the arena rather than the event's player list, so the bots' tanks get turns too.
	local order = table.clone(Loader.ArenaService:Tanks(matchId))
	local first = RoundService:PracticeKind(matchId) == "First"
	if GameModes.IsTeams(RoundService:GetMode(matchId)) then
		table.sort(order, function(a: Tank, b: Tank): boolean
			return a.x < b.x
		end)
	elseif first then
		table.sort(order, function(a: Tank, b: Tank): boolean
			return a.player ~= nil and b.player == nil
		end)
	end
	local turns: Turns = {
		matchId = matchId,
		order = order,
		lastIndex = 0,
		current = nil,
		timer = TimerKit.Start(0),
		preGame = nil,
		holding = first,
		turnsTaken = {},
		round = 0,
		roundTanks = {},
		turnNumber = 0,
		wind = 0,
		resolving = false,
		token = 0,
		sides = nil,
		lastSide = 0,
		heroTeam = nil,
		suddenDeath = false,
		teamHarm = {},
		teamTurns = false,
		squad = nil,
		locks = {},
	}
	local teams: { [number]: { Tank } } = {}
	local teamIds: { number } = {}
	for _, tank in order do
		if tank.team ~= 0 then
			if not teams[tank.team] then
				teams[tank.team] = {}
				table.insert(teamIds, tank.team)
			end
			table.insert(teams[tank.team], tank)
		end
	end
	if #teamIds >= 2 then
		table.sort(teamIds)
		local smallest, uneven = teamIds[1], false
		for _, team in teamIds do
			if #teams[team] ~= #teams[teamIds[1]] then
				uneven = true
			end
			if #teams[team] < #teams[smallest] then
				smallest = team
			end
		end
		local kind = RoundService:PracticeKind(matchId)
		turns.teamTurns = TEAM_TURNS.Enabled
			and not (kind and SINGLE_TURN_KINDS[kind])
			and not RoundService:IsTestRange(matchId)
		if uneven or turns.teamTurns then
			local sides = {}
			for _, team in teamIds do
				table.insert(sides, { tanks = teams[team], cursor = 0 })
			end
			turns.sides = sides
		end
		if uneven then
			turns.heroTeam = smallest
		end
	end
	playerGoesFirst(turns)
	turnsOf[matchId] = turns
	for _, tank in order do
		if tank.player then
			idleTurns[tank.player] = nil
		end
	end

	local function openPlay()
		turns.holding = false
		for _, tank in order do
			if tank.alive then
				Loader.DraftService:Deal(tank)
			end
		end
		local timer = TimerKit.Start(if first then FirstMatchConfig.PreGameSeconds else RoundConfig.Turn.PreGameSeconds)
		turns.preGame = timer
		Loader.ArenaService:SetFreeMove(matchId, true)
		fire(turns, TurnState, {
			userId = 0,
			pregame = true,
			startedAt = timer.startedAt,
			duration = timer.duration,
			wind = 0,
			turnNumber = 0,
		})
	end
	if not first then
		openPlay()
		return
	end
	task.spawn(function()
		Loader.FirstMatchService:AwaitRolls(matchId)
		if turnsOf[matchId] == turns then
			openPlay()
		end
	end)
end

local function stopTurns(matchId: number)
	local turns = turnsOf[matchId]
	if not turns then
		return
	end
	turns.token += 1
	turnsOf[matchId] = nil
	finalTurn[matchId] = turns.turnNumber
	finalTaken[matchId] = turns.turnsTaken
	Loader.ArenaService:SetFreeMove(matchId, false)
	Loader.ArenaService:SetActive(matchId, nil)
end

-- Admin test (/ko): a small direct hit that destroys `victim`, resolved like a real blast from `shooter`, so every
-- client plays the kill (the wreck's boom, the K.O. splash) and the round ends the usual way.
function TurnService:KnockOut(shooter: Tank, victim: Tank): boolean
	local turns = turnsOf[shooter.matchId]
	if not turns or turns.resolving or not victim.alive or victim.matchId ~= shooter.matchId then
		return false
	end
	local lethal = victim.health + victim.armor + victim.maxHealth
	local blast: BlastOps.Blast = {
		x = victim.x,
		y = victim.y + TankConfig.BodySize.Y / 2,
		radius = KNOCK_OUT_RADIUS,
		crater = KNOCK_OUT_RADIUS,
		damage = lethal,
		maxDamage = lethal,
		effect = "Carve",
		shape = "Circle",
		directId = victim.userId,
		targetId = victim.userId,
	}
	local shot: ShotInfo = { userId = shooter.userId, weaponId = WeaponConfig.Default, damageMul = 1, blasts = 1 }
	applyBlast(turns, shooter, shot, blast, 1)
	return true
end

-- Picks the turns back up after a stage respawn: the next tank in order goes, whoever's turn was cut short.
function TurnService:Resume(matchId: number)
	local turns = turnsOf[matchId]
	if not turns or turns.resolving then
		return
	end
	turns.current = nil
	beginTurn(turns)
end

function TurnService:IsSuddenDeath(matchId: number): boolean
	local turns = turnsOf[matchId]
	return turns ~= nil and turns.suddenDeath
end

-- Starts Sudden Death in match `matchId` now, whatever the round (admin /suddendeath); clients get the banner at once.
-- False when the match has no turns running or it has already begun.
function TurnService:StartSuddenDeath(matchId: number): boolean
	local turns = turnsOf[matchId]
	if not turns or turns.suddenDeath then
		return false
	end
	startSuddenDeath(turns, true)
	local current = turns.current
	if turns.squad then
		sendSquadTurn(turns)
	elseif current then
		sendTurn(turns, current)
	end
	return true
end

-- Ends `tank`'s turn early when it changes hands mid-turn (a Bot Takeover's player left); the next tank goes.
function TurnService:Pass(tank: Tank)
	local turns = turnsOf[tank.matchId]
	-- In a team turn the rest of the side plays on; a tank handed back to its bot plays out the turn itself.
	local squad = if turns then turns.squad else nil
	if turns and squad and table.find(squad, tank) then
		if tank.bot and tank.alive and not lockOf(turns, tank) and Loader.BotService then
			task.spawn(Loader.BotService.PlayTurn, Loader.BotService, tank, turns.turnNumber)
		end
		return
	end
	if turns and not turns.resolving and turns.current == tank then
		turns.current = nil
		beginTurn(turns)
	end
end

-- Whether `tank` may still aim and fire this turn: its own turn, or a team turn it has not locked in yet.
function TurnService:CanAct(tank: Tank): boolean
	local turns = turnsOf[tank.matchId]
	if not turns or turns.resolving or not tank.alive then
		return false
	end
	local squad = turns.squad
	if squad then
		return table.find(squad, tank) ~= nil and lockOf(turns, tank) == nil
	end
	return turns.current == tank
end

-- Whether `tank`'s turn is in progress (a team turn counts for every tank on the side, locked in or not).
function TurnService:InTurn(tank: Tank): boolean
	local turns = turnsOf[tank.matchId]
	if not turns then
		return false
	end
	local squad = turns.squad
	return turns.current == tank or (squad ~= nil and table.find(squad, tank) ~= nil)
end

function TurnService:IsResolving(matchId: number): boolean
	local turns = turnsOf[matchId]
	return turns ~= nil and turns.resolving
end

function TurnService:Wind(matchId: number): number
	local turns = turnsOf[matchId]
	return if turns then turns.wind else 0
end

function TurnService:Current(matchId: number): Player?
	local turns = turnsOf[matchId]
	local current = turns and turns.current
	return if current then current.player else nil
end

function TurnService:CurrentTank(matchId: number): Tank?
	local turns = turnsOf[matchId]
	return if turns then turns.current else nil
end

function TurnService:TurnNumber(matchId: number): number
	local turns = turnsOf[matchId]
	return if turns then turns.turnNumber else finalTurn[matchId] or 0
end

-- Turns this tank has been given so far this round, including the current one.
function TurnService:TurnsTaken(tank: Tank): number
	local turns = turnsOf[tank.matchId]
	local taken = if turns then turns.turnsTaken else finalTaken[tank.matchId]
	return if taken then taken[tank] or 0 else 0
end

-- The exact input the real shot is simulated with, so the bot aims with the same physics.
function TurnService:PlanInput(tank: Tank, weapon: WeaponConfig.Weapon, angle: number, power: number): PlanCore.Input
	return planInput(tank, weapon, angle, power)
end

-- The one path a shot takes, from a player's FireShot or from the bot. Callers pass finite numbers.
function TurnService:Fire(tank: Tank?, weaponId: any, angle: number, power: number): (boolean, string?)
	local turns = if tank then turnsOf[tank.matchId] else nil
	local squad = if turns then turns.squad else nil
	local inTurn = turns ~= nil and tank ~= nil and (tank == turns.current or (squad ~= nil and table.find(squad, tank) ~= nil))
	if not turns or turns.resolving or tank == nil or not inTurn or not tank.alive then
		return false, "NotYourTurn"
	end
	if squad and lockOf(turns, tank) then
		return false, "LockedIn"
	end
	local weapon = if type(weaponId) == "string" then WeaponConfig.Weapons[weaponId] else nil
	if not weapon or not tank.unlocked[weapon.id] then
		return false, "UnknownWeapon"
	end
	if weapon.ammo ~= nil and (tank.ammo[weapon.id] or 0) <= 0 then
		return false, "OutOfAmmo"
	end
	if squad then
		lockIn(turns, tank, weapon, angle, power)
		return true, nil
	end

	tank.angle = math.clamp(angle, TankConfig.AngleMin, TankConfig.AngleMax)
	tank.power = math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
	tank.moveDir = 0
	if weapon.ammo ~= nil then
		tank.ammo[weapon.id] -= 1
	end

	local input = planInput(tank, weapon, tank.angle, tank.power)
	local plan = ShotPlan.Build(input)
	turns.resolving = true
	local player: Player? = tank.player
	if player then
		idleTurns[player] = 0
	end
	turns.timer = TimerKit.Start(0)
	Loader.ArenaService:SetActive(turns.matchId, nil)
	local shot = announceShot(turns, tank, weapon, plan, input)
	task.spawn(replay, turns, tank, shot, plan, turns.token)
	return true, nil
end

-- Match `matchId`'s turn as it stands, to one player who starts seeing it mid-match (a watcher).
function TurnService:SendState(player: Player, matchId: number)
	local turns = turnsOf[matchId]
	if not turns then
		return
	end
	local preGame = turns.preGame
	if preGame then
		TurnState:FireClient(player, {
			userId = 0,
			pregame = true,
			startedAt = preGame.startedAt,
			duration = preGame.duration,
			wind = 0,
			turnNumber = 0,
		})
		return
	end
	local payload: { [string]: any } = {
		userId = 0,
		startedAt = turns.timer.startedAt,
		duration = turns.timer.duration,
		wind = turns.wind,
		turnNumber = turns.turnNumber,
		suddenDeath = turns.suddenDeath,
	}
	local squad = turns.squad
	if turns.holding then
		payload.airdrop = true
	elseif squad then
		local ids = {}
		for _, tank in squad do
			table.insert(ids, tank.userId)
		end
		payload.userId = if squad[1] then squad[1].userId else 0
		payload.userIds = ids
		payload.team = if squad[1] then squad[1].team else 0
	elseif turns.current then
		payload.userId = turns.current.userId
	else
		return
	end
	TurnState:FireClient(player, payload)
	if squad then
		local locked = {}
		for _, lock in turns.locks do
			table.insert(locked, lock.tank.userId)
		end
		TeamLocks:FireClient(player, { turnNumber = turns.turnNumber, locked = locked })
	end
end

function TurnService:Init() end

function TurnService:Start()
	FireShot.OnServerEvent:Connect(handleFire)

	GameEvents.RoundStarted:Connect(function(matchId: number)
		startTurns(matchId)
	end)
	GameEvents.RoundEnded:Connect(function(matchId: number)
		stopTurns(matchId)
	end)
	GameEvents.MatchClosed:Connect(function(matchId: number)
		stopTurns(matchId)
		finalTurn[matchId] = nil
		finalTaken[matchId] = nil
	end)

	Players.PlayerRemoving:Connect(function(player)
		idleTurns[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			for _, turns in table.clone(turnsOf) do
				local ok, err = pcall(tickMatch, turns)
				if not ok then
					log:Error("match %d turn tick failed: %s", turns.matchId, tostring(err))
				end
			end
		end
	end)
end

return TurnService
