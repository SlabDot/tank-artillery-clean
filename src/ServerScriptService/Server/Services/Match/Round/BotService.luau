--!strict
local RunService = game:GetService("RunService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local BotConfig = require("@game/ReplicatedStorage/Shared/Config/Match/BotConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local BotIdentity = require("@game/ReplicatedStorage/Shared/Util/Match/BotIdentity")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local ShotPlan = require("@game/ServerScriptService/Modules/Weapons/ShotPlan")
local FirstMatchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FirstMatchConfig")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

local SELF_HIT_PENALTY = 1000
local PLAN_BUDGET_SECONDS = 0.003
local FIRST_MATCH_ROUND_ATTRIBUTE = "FirstMatchRound"
local REMATCH_ROUND = 2
-- The practice duel's opponent says what it is; queue-fill bots get identities from BotIdentity instead.
local TRAINING_BOT = {
	userId = BotConfig.UserId,
	name = BotConfig.Name,
	displayName = BotConfig.Name,
	level = BotConfig.Level,
	skinId = SkinConfig.Default,
	explosionId = ExplosionConfig.Default,
	classId = "Standard",
}
local ROOKIE_BOT = table.clone(TRAINING_BOT)
ROOKIE_BOT.name = FirstMatchConfig.Bot.Name
ROOKIE_BOT.displayName = FirstMatchConfig.Bot.Name
ROOKIE_BOT.level = FirstMatchConfig.Bot.Level

-- ArenaService.Tank; the bot's own tank has `bot = true` and no player.
type Tank = any

local BotService = {}

local log = Log.new("BotService")
local frameNumber = 0
local budgetFrame = -1
local plansThisFrame = 0
local budgetStart = 0
-- Shots each bot tank has fired this match; weak keys, so a finished match's tanks drop out.
local shotsFired: { [Tank]: number } = setmetatable({}, { __mode = "k" }) :: any

type Tuning = { ThinkSeconds: number, AngleJitter: number, PowerJitter: number, SpecialChance: number }

-- The rookie bot in a new player's first match plays the easier hand; a stage's bots play their skill's.
local function tuning(tank: Tank): Tuning
	if Loader.RoundService:PracticeKind(tank.matchId) == "First" then
		return FirstMatchConfig.Bot
	end
	local skill = tank.skill and (StageConfig.Skills :: any)[tank.skill]
	return skill or BotConfig
end

-- A bot taken over by a player (RoundService:TakeOverBot) mid-think stops: the player drives it from then on.
local function stillTurn(tank: Tank, turn: number): boolean
	local TurnService = Loader.TurnService
	return tank.alive
		and tank.bot
		and TurnService:CurrentTank(tank.matchId) == tank
		and TurnService:TurnNumber(tank.matchId) == turn
end

local function teammates(a: Tank, b: Tank): boolean
	return a.team ~= 0 and a.team == b.team and GameModes.IsTeams(Loader.RoundService:GetMode(a.matchId))
end

local function pickTarget(tank: Tank): Tank?
	local best: Tank? = nil
	local bestGap = math.huge
	for _, other in Loader.ArenaService:Tanks(tank.matchId) do
		local gap = math.abs(other.x - tank.x)
		if other ~= tank and other.alive and not teammates(tank, other) and gap < bestGap then
			best, bestGap = other, gap
		end
	end
	return best
end

local function usable(tank: Tank, weapon: WeaponConfig.Weapon?): boolean
	return weapon ~= nil
		and weapon.damage > 0
		and tank.unlocked[weapon.id] == true
		and (weapon.ammo == nil or (tank.ammo[weapon.id] or 0) > 0)
end

local function pickWeapon(tank: Tank): WeaponConfig.Weapon?
	local default = WeaponConfig.Weapons[WeaponConfig.Default]
	local specials: { WeaponConfig.Weapon } = {}
	local unlimited: { WeaponConfig.Weapon } = {}
	for _, id in WeaponConfig.Order do
		local weapon = WeaponConfig.Weapons[id]
		if usable(tank, weapon) then
			table.insert(if weapon.ammo == nil then unlimited else specials, weapon :: WeaponConfig.Weapon)
		end
	end
	-- Never the same special twice running while it has another, so a bot's turns look varied.
	if #specials > 1 and tank.lastSpecial then
		for index, weapon in specials do
			if weapon.id == tank.lastSpecial then
				table.remove(specials, index)
				break
			end
		end
	end
	if #specials > 0 and math.random() < tuning(tank).SpecialChance then
		local weapon = specials[math.random(#specials)]
		tank.lastSpecial = weapon.id
		return weapon
	end
	if usable(tank, default) then
		return default
	end
	return unlimited[1] or specials[1]
end

-- Every bot thinking on this server shares one budget per frame (a plan count and a time cap), so several bot-filled
-- matches side by side never stall the frame that moves tanks and flushes packets for everyone.
local function throttle()
	local frame = frameNumber
	if frame ~= budgetFrame then
		budgetFrame, plansThisFrame, budgetStart = frame, 0, os.clock()
	end
	plansThisFrame += 1
	if plansThisFrame > BotConfig.PlansPerFrame or os.clock() - budgetStart > PLAN_BUDGET_SECONDS then
		task.wait()
		throttle()
	end
end

local function score(tank: Tank, target: Tank, weapon: WeaponConfig.Weapon, angle: number, power: number): number
	throttle()

	local plan = ShotPlan.Build(Loader.TurnService:PlanInput(tank, weapon, angle, power))
	local aimY = target.y + TankConfig.BodySize.Y / 2
	local best = math.huge
	local selfHit = false
	for _, op in plan.ops do
		local blast = op.blast
		if blast then
			best = math.min(best, math.sqrt((blast.x - target.x) ^ 2 + (blast.y - aimY) ^ 2))
			for _, other in Loader.ArenaService:Tanks(tank.matchId) do
				local own = other == tank or teammates(tank, other)
				if own and other.alive and math.abs(blast.x - other.x) < blast.radius + TankConfig.HitRadius then
					selfHit = true
				end
			end
		end
	end
	return if selfHit then best + SELF_HIT_PENALTY else best
end

local function aim(tank: Tank, target: Tank, weapon: WeaponConfig.Weapon): (number, number)
	local toward = function(elevation: number): number
		return if target.x >= tank.x then elevation else 180 - elevation
	end
	local angleStep = (BotConfig.AngleHigh - BotConfig.AngleLow) / math.max(1, BotConfig.AngleSteps - 1)
	local powerStep = (TankConfig.PowerMax - TankConfig.PowerMin) / math.max(1, BotConfig.PowerSteps - 1)

	local bestElevation, bestPower, bestScore = BotConfig.AngleLow, TankConfig.PowerStart, math.huge
	local function try(elevation: number, power: number)
		elevation = math.clamp(elevation, BotConfig.AngleLow, BotConfig.AngleHigh)
		power = math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
		local value = score(tank, target, weapon, toward(elevation), power)
		if value < bestScore then
			bestElevation, bestPower, bestScore = elevation, power, value
		end
	end

	for angleIndex = 0, BotConfig.AngleSteps - 1 do
		for powerIndex = 0, BotConfig.PowerSteps - 1 do
			try(BotConfig.AngleLow + angleIndex * angleStep, TankConfig.PowerMin + powerIndex * powerStep)
			if bestScore <= BotConfig.GoodEnough then
				return toward(bestElevation), bestPower
			end
		end
	end
	for _ = 1, BotConfig.RefinePasses do
		if bestScore <= BotConfig.GoodEnough then
			break
		end
		angleStep, powerStep = angleStep / 2, powerStep / 2
		local centerElevation, centerPower = bestElevation, bestPower
		for dAngle = -1, 1 do
			for dPower = -1, 1 do
				if dAngle ~= 0 or dPower ~= 0 then
					try(centerElevation + dAngle * angleStep, centerPower + dPower * powerStep)
				end
			end
		end
	end
	return toward(bestElevation), bestPower
end

-- Where the Rookie Bot aims instead of at its target: on the ground MissDistance studs short of it, so its shells
-- still fly at the player but always land in front of them.
local function shortOf(tank: Tank, target: Tank): Tank
	local toward = if target.x >= tank.x then 1 else -1
	local rematch = target.player ~= nil and target.player:GetAttribute(FIRST_MATCH_ROUND_ATTRIBUTE) == REMATCH_ROUND
	local miss = if rematch then FirstMatchConfig.Bot.RematchMissDistance else FirstMatchConfig.Bot.MissDistance
	local x = target.x - toward * miss
	return { x = x, y = Terrain.HeightAt(Loader.ArenaService:Heights(tank.matchId), x) }
end

local function jitter(amount: number): number
	return (math.random() * 2 - 1) * amount
end

-- The practice duel's opponent, as seated in a round or filed in a match server's roster.
function BotService:TrainingBot(): { [string]: any }
	return table.clone(TRAINING_BOT)
end

-- The first match's opponent: the training bot under another name, at a lower level, playing an easier hand.
function BotService:RookieBot(): { [string]: any }
	return table.clone(ROOKIE_BOT)
end

-- A stage bot: the training bot under its spec's name, level, skill and health, dressed like a queue bot of its level
-- (avatar, skin, explosion, crate weapons).
local function stageBot(spec: StageConfig.BotSpec): { [string]: any }
	local bot: { [string]: any } = BotIdentity.Make(1, spec.level, TRAINING_BOT.userId)[1] :: any
	bot.name = spec.name
	bot.displayName = spec.name
	bot.level = spec.level
	bot.skill = spec.skill
	bot.health = spec.health
	bot.skinId = spec.skinId or bot.skinId
	bot.explosionId = spec.explosionId or bot.explosionId
	if spec.weapons then
		bot.weapons = table.clone(spec.weapons)
	end
	return bot
end

-- A stage's opposing bots, as seated in a round or filed in a match server's roster.
function BotService:StageBots(stage: StageConfig.Stage): { { [string]: any } }
	local list = {}
	for _, spec in stage.bots do
		table.insert(list, stageBot(spec))
	end
	return list
end

-- The seats of a stage match: the player (with any `allies` bots beside them) on one side, its bots on the other.
function BotService:StageSeats(stage: StageConfig.Stage, player: any): { any }
	local teams = stage.mode == "Teams"
	local seats: { any } = { { player = player, team = if teams then 1 else 0 } }
	for _, spec in (stage :: any).allies or {} do
		table.insert(seats, { bot = stageBot(spec), team = if teams then 1 else 0 })
	end
	for _, bot in self:StageBots(stage) do
		table.insert(seats, { bot = bot, team = if teams then 2 else 0 })
	end
	return seats
end

function BotService:StartStage(player: Player, stage: StageConfig.Stage): boolean
	if player.Parent == nil then
		return false
	end
	local started = Loader.RoundService:StartMatch(stage.mode, self:StageSeats(stage, player), "Stage", stage.id)
	if started then
		log:Info("stage %s for %s", stage.id, player.Name)
	end
	return started
end

function BotService:StartFirstMatch(player: Player): boolean
	if player.Parent == nil then
		return false
	end
	local seats: { any } = { { player = player, team = 0 }, { bot = ROOKIE_BOT, team = 0 } }
	local started = Loader.RoundService:StartMatch(BotConfig.Mode :: any, seats, "First")
	if started then
		log:Info("first match for %s", player.Name)
	end
	return started
end

function BotService:StartTestRange(player: Player): boolean
	if player.Parent == nil then
		return false
	end
	local dummy = table.clone(TRAINING_BOT)
	dummy.name = BotConfig.TestRange.Name
	dummy.displayName = BotConfig.TestRange.Name
	dummy.health = BotConfig.TestRange.Health
	local seats: { any } = { { player = player, team = 0 }, { bot = dummy, team = 0 } }
	local started, matchId = Loader.RoundService:StartMatch(BotConfig.Mode :: any, seats, "Bot")
	if started and matchId then
		Loader.RoundService:SetTestRange(matchId)
		log:Info("test range for %s", player.Name)
	end
	return started
end

function BotService:StartDuel(player: Player): boolean
	if player.Parent == nil then
		return false
	end
	local seats: { any } = { { player = player, team = 0 }, { bot = TRAINING_BOT, team = 0 } }
	local started = Loader.RoundService:StartMatch(BotConfig.Mode :: any, seats, "Bot")
	if started then
		log:Info("practice duel for %s", player.Name)
	end
	return started
end

-- Swings the barrel to its aim the way a player drags it, relayed so every client sees it move.
local function sweep(tank: Tank, turn: number, angle: number, power: number)
	local fromAngle, fromPower = tank.angle, tank.power
	local started = os.clock()
	while stillTurn(tank, turn) do
		local t = math.min((os.clock() - started) / BotConfig.AimSweepSeconds, 1)
		local eased = t * t * (3 - 2 * t)
		tank.angle = fromAngle + (angle - fromAngle) * eased
		tank.power = fromPower + (power - fromPower) * eased
		Loader.ArenaService:BroadcastAim(tank)
		if t >= 1 then
			return
		end
		task.wait(BotConfig.AimSendGap)
	end
end

function BotService:PlayTurn(tank: Tank, turn: number)
	local hand = tuning(tank)
	task.wait(math.max(0.3, hand.ThinkSeconds + jitter(BotConfig.ThinkJitter)))
	if not stillTurn(tank, turn) then
		return
	end
	local target = pickTarget(tank)
	local weapon = pickWeapon(tank)
	if not target or not weapon then
		return
	end

	local rookie = Loader.RoundService:PracticeKind(tank.matchId) == "First"
	local angle, power = aim(tank, if rookie then shortOf(tank, target) else target, weapon)
	local shots = shotsFired[tank] or 0
	shotsFired[tank] = shots + 1
	local spread = if rookie then 1 else math.max(BotConfig.ZeroInFloor, BotConfig.ZeroIn ^ shots)
	if not stillTurn(tank, turn) then
		return
	end
	sweep(
		tank,
		turn,
		math.clamp(angle + jitter(hand.AngleJitter * spread), TankConfig.AngleMin, TankConfig.AngleMax),
		math.clamp(power + jitter(hand.PowerJitter * spread), TankConfig.PowerMin, TankConfig.PowerMax)
	)
	if not stillTurn(tank, turn) then
		return
	end
	Loader.ArenaService:SendTank(tank)

	task.wait(BotConfig.AimSeconds)
	if not stillTurn(tank, turn) then
		return
	end
	local ok, reason = Loader.TurnService:Fire(tank, weapon.id, tank.angle, tank.power)
	if not ok then
		log:Warn("bot shot refused: %s", tostring(reason))
	end
end

function BotService:Init() end

function BotService:Start()
	RunService.Heartbeat:Connect(function()
		frameNumber += 1
	end)
end

return BotService
