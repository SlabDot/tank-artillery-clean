--!strict
local RunService = game:GetService("RunService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local BotConfig = require("@game/ReplicatedStorage/Shared/Config/Match/BotConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local BotIdentity = require("@game/ReplicatedStorage/Shared/Util/Match/BotIdentity")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local ShotPlan = require("@game/ServerScriptService/Modules/Weapons/ShotPlan")
local FirstMatchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FirstMatchConfig")
local ChallengeConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ChallengeConfig")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

local SELF_HIT_PENALTY = 1000
-- A hinted aim must land a blast this close (studs) to the opponent's middle, so it reads as a hit.
local COACH_REACH = 5
local COACH_PASSES = 5
local MISS_POLL_SECONDS = 0.5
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

-- ArenaService.Tank; the bot's own tank has `bot = true` and no player.
type Tank = any

local BotService = {}

local log = Log.new("BotService")
local frameNumber = 0
local budgetFrame = -1
local plansThisFrame = 0
local budgetStart = 0
-- Per bot tank this match (weak keys, so a finished match's tanks drop out): shots fired, its play style, and who it
-- last aimed at. Per target tank: the comeback factor on misses aimed at it.
local shotsFired: { [Tank]: number } = setmetatable({}, { __mode = "k" }) :: any
local styles: { [Tank]: BotConfig.Style } = setmetatable({}, { __mode = "k" }) :: any
local targetOf: { [Tank]: Tank } = setmetatable({}, { __mode = "k" }) :: any
local comebackOn: { [Tank]: number } = setmetatable({}, { __mode = "k" }) :: any
-- Per tank: the enemy tank that last hit it, when a bot may next send a sticker, whether its latest shot hit an enemy,
-- and whether it has already cheered its win.
local lastHitBy: { [Tank]: Tank } = setmetatable({}, { __mode = "k" }) :: any
local emoteReadyAt: { [Tank]: number } = setmetatable({}, { __mode = "k" }) :: any
local landed: { [Tank]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local celebrated: { [Tank]: boolean } = setmetatable({}, { __mode = "k" }) :: any

type Tuning = {
	ThinkSeconds: number,
	AngleJitter: number,
	PowerJitter: number,
	SpecialChance: number,
	Miss: number?,
	ZeroInFloor: number?,
}

-- The rookie bot in a new player's first match plays the easier hand; a stage's bots play their skill's.
local function tuning(tank: Tank): Tuning
	if Loader.RoundService:PracticeKind(tank.matchId) == "First" then
		return FirstMatchConfig.Bot :: any
	end
	local skill = tank.skill and (StageConfig.Skills :: any)[tank.skill]
	return skill or BotConfig
end

-- A bot taken over by a player (RoundService:TakeOverBot) mid-think stops: the player drives it from then on.
local function stillTurn(tank: Tank, turn: number): boolean
	local TurnService = Loader.TurnService
	return tank.alive
		and tank.bot
		and TurnService:CanAct(tank)
		and TurnService:TurnNumber(tank.matchId) == turn
end

local function teammates(a: Tank, b: Tank): boolean
	return a.team ~= 0 and a.team == b.team and GameModes.IsTeams(Loader.RoundService:GetMode(a.matchId))
end

-- A queue or practice bot's play style, dealt once per match; nil for stage bots and the first match's rookie, which
-- keep their own tuning.
local function styleOf(tank: Tank): BotConfig.Style?
	if tank.skill or Loader.RoundService:PracticeKind(tank.matchId) == "First" then
		return nil
	end
	local style = styles[tank]
	if style then
		return style
	end
	local total = 0
	for _, option in BotConfig.Styles do
		total += option.weight
	end
	local roll = math.random() * total
	local picked = BotConfig.Styles[#BotConfig.Styles]
	for _, option in BotConfig.Styles do
		roll -= option.weight
		if roll <= 0 then
			picked = option
			break
		end
	end
	styles[tank] = picked
	return picked
end

local function share(other: Tank): number
	return if other.alive then other.health / math.max(1, other.maxHealth) else 0
end

-- How many other bots of this match are aiming at `target` right now.
local function aimedAt(tank: Tank, target: Tank): number
	local count = 0
	for other, aimed in targetOf do
		if aimed == target and other ~= tank and other.alive and other.matchId == tank.matchId then
			count += 1
		end
	end
	return count
end

-- Weighs the style's pick against revenge, other bots' aim and a preference for bots over players (BotConfig.Spread),
-- so a match's bots do not all pile onto the same tank.
local function spreadFire(tank: Tank, open: { Tank }, styled: Tank): Tank
	local rules = BotConfig.Spread
	local botOnOffer = false
	for _, enemy in open do
		botOnOffer = botOnOffer or enemy.bot == true
	end
	local revenge = lastHitBy[tank]
	local best, bestScore = styled, -math.huge
	for _, enemy in open do
		local value = (if enemy == styled then rules.Style else 0)
			+ (if enemy == revenge then rules.Revenge else 0)
			- aimedAt(tank, enemy) * rules.PerAimer
			- (if enemy.player and botOnOffer then rules.Player else 0)
			+ math.random() * rules.Wander
		if value > bestScore then
			best, bestScore = enemy, value
		end
	end
	return best
end

-- Who to shoot: by the bot's style, among its living enemies, never letting more than MaxShareOnOne of the other bots
-- pile onto one player.
local function pickTarget(tank: Tank, style: BotConfig.Style?): Tank?
	local tanks = Loader.ArenaService:Tanks(tank.matchId)
	local enemies: { Tank } = {}
	local bots = 0
	for _, other in tanks do
		if other.bot and other.alive and other ~= tank then
			bots += 1
		end
		if other ~= tank and other.alive and not teammates(tank, other) then
			table.insert(enemies, other)
		end
	end
	if #enemies == 0 then
		return nil
	end
	local cap = math.max(1, math.ceil(bots * BotConfig.MaxShareOnOne))
	local open: { Tank } = {}
	for _, enemy in enemies do
		if enemy.bot or aimedAt(tank, enemy) < cap then
			table.insert(open, enemy)
		end
	end
	if #open == 0 then
		open = enemies
	end
	local kind = if style then style.target else "Nearest"
	local best = open[1]
	if kind == "Random" then
		best = open[math.random(#open)]
	else
		for _, enemy in open do
			local better = if kind == "Weakest"
				then share(enemy) < share(best)
				elseif kind == "Leader" then enemy.health > best.health
				else math.abs(enemy.x - tank.x) < math.abs(best.x - tank.x)
			if better then
				best = enemy
			end
		end
	end
	if style then
		best = spreadFire(tank, open, best)
	end
	targetOf[tank] = best
	return best
end

-- The comeback factor on misses aimed at a player: it drifts toward keeping the fight close (see BotConfig.Comeback).
local function comeback(tank: Tank, target: Tank): number
	if not target.player then
		return 1
	end
	local total, count = 0, 0
	for _, other in Loader.ArenaService:Tanks(tank.matchId) do
		if other ~= target and not teammates(target, other) then
			total += share(other)
			count += 1
		end
	end
	local others = if count > 0 then total / count else share(target)
	local rules = BotConfig.Comeback
	local goal = math.clamp(1 + (others - share(target)) * rules.Strength, rules.Min, rules.Max)
	local current = comebackOn[target] or 1
	current += (goal - current) * rules.Smoothing
	comebackOn[target] = current
	return current
end

local function usable(tank: Tank, weapon: WeaponConfig.Weapon?): boolean
	return weapon ~= nil
		and weapon.damage > 0
		and tank.unlocked[weapon.id] == true
		and (weapon.ammo == nil or (tank.ammo[weapon.id] or 0) > 0)
end

local function pickWeapon(tank: Tank, specialChance: number): WeaponConfig.Weapon?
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
	if #specials > 0 and math.random() < specialChance then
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
	if plansThisFrame > BotConfig.PlansPerFrame or os.clock() - budgetStart > BotConfig.PlanBudgetSeconds then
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

-- The best angle and power to land `weapon` on `target`, and how far from it that lands (studs). `passes` refines
-- further than a bot needs, for the first match's hint.
local function aim(tank: Tank, target: Tank, weapon: WeaponConfig.Weapon, passes: number?): (number, number, number)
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
				return toward(bestElevation), bestPower, bestScore
			end
		end
	end
	for _ = 1, passes or BotConfig.RefinePasses do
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
	return toward(bestElevation), bestPower, bestScore
end

-- The first match's aim hint: the whole-number angle and power that land `weaponId` on the player's opponent this
-- turn, planned like a real shot (every weapon's own flight, wind and ground), or nil when none lands close enough.
function BotService:CoachAim(player: Player, weaponId: string): (number?, number?)
	local tank = Loader.ArenaService:TankOf(player)
	local weapon = WeaponConfig.Weapons[weaponId]
	if not tank or not tank.alive or not weapon or not tank.unlocked[weaponId] then
		return nil, nil
	end
	local target: Tank? = nil
	for _, other in Loader.ArenaService:Tanks(tank.matchId) do
		if other ~= tank and other.alive and not teammates(tank, other) then
			target = other
			break
		end
	end
	if not target then
		return nil, nil
	end
	local angle, power = aim(tank, target, weapon, COACH_PASSES)
	angle, power = math.round(angle), math.round(power)
	if score(tank, target, weapon, angle, power) > COACH_REACH then
		return nil, nil
	end
	return angle, power
end

-- A planned miss: the ground `studs` to one side of `target`, so the shot lands near it.
local function missPoint(tank: Tank, target: Tank, studs: number): Tank
	if studs <= 0 then
		return target
	end
	local side = if math.random() < 0.5 then -1 else 1
	local heights = Loader.ArenaService:Heights(tank.matchId)
	local x = math.clamp(target.x + side * studs, 0, Terrain.Width(heights))
	return { x = x, y = Terrain.HeightAt(heights, x) }
end

-- Drives for `seconds` (toward +1 or away -1 from x = `toward`), the way a player's held key does, then settles.
local function drive(tank: Tank, turn: number, toward: number, seconds: number)
	if tank.fuel <= 0 then
		return
	end
	tank.moveDir = if toward >= tank.x then 1 else -1
	tank.moveUntil = os.clock() + seconds
	task.wait(seconds)
	if stillTurn(tank, turn) then
		tank.moveDir = 0
		Loader.ArenaService:SendTank(tank)
	end
	task.wait(BotConfig.Drive.SettleSeconds)
end

local function driveSeconds(): number
	local rules = BotConfig.Drive
	return rules.MinSeconds + math.random() * (rules.MaxSeconds - rules.MinSeconds)
end

-- Where the Rookie Bot aims instead of at its target: on the ground MissDistance studs short of it, so its shells
-- still fly at the player but always land in front of them.
local function shortOf(tank: Tank, target: Tank): Tank
	local toward = if target.x >= tank.x then 1 else -1
	local x = target.x - toward * FirstMatchConfig.Bot.MissDistance
	return { x = x, y = Terrain.HeightAt(Loader.ArenaService:Heights(tank.matchId), x) }
end

local function jitter(amount: number): number
	return (math.random() * 2 - 1) * amount
end

-- The practice duel's opponent, as seated in a round or filed in a match server's roster.
function BotService:TrainingBot(): { [string]: any }
	return table.clone(TRAINING_BOT)
end

-- The first match's opponent: dressed and named like a queue-fill bot (a player-like identity), at a low level,
-- playing the rookie's easier hand.
function BotService:RookieBot(): { [string]: any }
	local bot: { [string]: any } = BotIdentity.Make(1, FirstMatchConfig.Bot.Level, TRAINING_BOT.userId)[1] :: any
	-- It plays the starter arsenal only, so the new player meets nothing they haven't got.
	bot.weapons = nil
	return bot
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

-- A challenge's boss tank, its health grown for the `humans` players it faces.
function BotService:ChallengeBot(challenge: ChallengeConfig.Challenge, humans: number): { [string]: any }
	local boss = challenge.boss
	local bot = stageBot({
		name = boss.name,
		level = boss.level,
		skill = boss.skill,
		health = math.floor(TankConfig.MaxHealth * boss.healthPerPlayer * math.max(1, humans)),
		skinId = boss.skinId,
		explosionId = boss.explosionId,
		weapons = boss.weapons,
	})
	bot.scale = boss.scale
	bot.signatureOnly = true
	bot.challenge = challenge.id
	return bot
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
	local seats: { any } = { { player = player, team = 0 }, { bot = self:RookieBot(), team = 0 } }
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

-- A bot that plays like a player (not the first match's scripted rookie or the test range dummy) and so emotes.
local function emotes(tank: Tank): boolean
	local RoundService = Loader.RoundService
	return tank.bot == true
		and tank.player == nil
		and RoundService:PracticeKind(tank.matchId) ~= "First"
		and not RoundService:IsTestRange(tank.matchId)
end

local function emote(tank: Tank, moment: string)
	local rules = BotConfig.Emotes
	local entry = rules.Moments[moment]
	if not entry or #entry.Stickers == 0 or not emotes(tank) or math.random() >= entry.Chance then
		return
	end
	local now = os.clock()
	if now < (emoteReadyAt[tank] or 0) then
		return
	end
	emoteReadyAt[tank] = now + rules.Cooldown
	local id = entry.Stickers[math.random(#entry.Stickers)]
	task.delay(rules.DelayMin + math.random() * (rules.DelayMax - rules.DelayMin), function()
		Loader.StickerService:SendAsBot(tank.matchId, tank.userId, id)
	end)
end

-- After a kill: when only one side is left standing, its bots cheer. Not while a destroyed stage player may still
-- come back (CONTINUE?).
local function celebrate(matchId: number)
	if Loader.RoundService:AwaitsRespawn(matchId) then
		return
	end
	local alive: { Tank } = {}
	for _, tank in Loader.ArenaService:Tanks(matchId) do
		if tank.alive then
			table.insert(alive, tank)
		end
	end
	for _, tank in alive do
		if tank ~= alive[1] and not teammates(alive[1], tank) then
			return
		end
	end
	for _, tank in alive do
		if not celebrated[tank] then
			celebrated[tank] = true
			emote(tank, "Won")
		end
	end
end

local function onTankHit(victimId: number, attackerId: number?, damage: number, killed: boolean)
	local ArenaService = Loader.ArenaService
	local victim = ArenaService:TankById(victimId)
	local attacker = if attackerId then ArenaService:TankById(attackerId) else nil
	if not victim then
		return
	end
	local hard = killed or damage >= BotConfig.Emotes.HardHit
	if attacker and attacker ~= victim then
		lastHitBy[victim] = attacker
		landed[attacker] = true
	end
	if killed then
		-- Deferred past the rest of the blast's hits, so a shot that destroys several tanks is judged once.
		task.defer(celebrate, victim.matchId)
		emote(victim, "Destroyed")
	elseif hard then
		emote(victim, "HitHard")
	end
	if attacker and attacker ~= victim and hard then
		task.defer(function()
			if not celebrated[attacker] then
				emote(attacker, "GoodHit")
			end
		end)
	end
end

-- A fired shot that has hit no enemy by the time its turn moves on was a miss.
local function watchMiss(tank: Tank, turn: number)
	local deadline = os.clock() + BotConfig.Emotes.MissWaitSeconds
	while Loader.TurnService:TurnNumber(tank.matchId) == turn and os.clock() < deadline do
		task.wait(MISS_POLL_SECONDS)
	end
	if tank.alive and not landed[tank] and Loader.RoundService:GetPhase(tank.matchId) == "Active" then
		emote(tank, "Missed")
	end
end

-- Swings the barrel to its aim the way a player drags it, relayed so every client sees it move.
local function sweep(tank: Tank, turn: number, angle: number, power: number, weaponId: string)
	local fromAngle, fromPower = tank.angle, tank.power
	local started = os.clock()
	while stillTurn(tank, turn) do
		local t = math.min((os.clock() - started) / BotConfig.AimSweepSeconds, 1)
		local eased = t * t * (3 - 2 * t)
		tank.angle = fromAngle + (angle - fromAngle) * eased
		tank.power = fromPower + (power - fromPower) * eased
		Loader.ArenaService:BroadcastAim(tank, weaponId)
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
	local style = styleOf(tank)
	local target = pickTarget(tank, style)
	local weapon = pickWeapon(tank, if style then style.special else hand.SpecialChance)
	if not target or not weapon then
		return
	end
	-- Some styles take a few metres' drive first, like a player lining up a better angle.
	if style and math.random() < style.drive then
		drive(tank, turn, if math.random() < 0.6 then target.x else 2 * tank.x - target.x, driveSeconds())
		if not stillTurn(tank, turn) then
			return
		end
	end

	local rookie = Loader.RoundService:PracticeKind(tank.matchId) == "First"
	local shots = shotsFired[tank] or 0
	shotsFired[tank] = shots + 1
	local spread = if rookie then 1 else math.max(hand.ZeroInFloor or BotConfig.ZeroInFloor, BotConfig.ZeroIn ^ shots)
	local aimPoint = target
	if rookie then
		aimPoint = shortOf(tank, target)
	else
		local scale = spread * (hand.Miss or BotConfig.Miss) * (if style then style.aim else 1)
		local roll = BotConfig.MissFloor + (1 - BotConfig.MissFloor) * math.random()
		aimPoint = missPoint(tank, target, BotConfig.MissStuds * scale * comeback(tank, target) * roll)
	end
	local angle, power, landsOff = aim(tank, aimPoint, weapon)
	-- No aim gets near (a hill in the way): drive toward the target and try again, instead of wasting the shot.
	if not rookie and landsOff > BotConfig.Drive.BlockedStuds and tank.fuel > 0 and stillTurn(tank, turn) then
		drive(tank, turn, target.x, driveSeconds())
		if not stillTurn(tank, turn) then
			return
		end
		angle, power = aim(tank, aimPoint, weapon)
	end
	if not stillTurn(tank, turn) then
		return
	end
	local wobble = if rookie then 1 else BotConfig.AimWobble
	sweep(
		tank,
		turn,
		math.clamp(angle + jitter(hand.AngleJitter * spread * wobble), TankConfig.AngleMin, TankConfig.AngleMax),
		math.clamp(power + jitter(hand.PowerJitter * spread * wobble), TankConfig.PowerMin, TankConfig.PowerMax),
		weapon.id
	)
	if not stillTurn(tank, turn) then
		return
	end
	Loader.ArenaService:SendTank(tank)

	task.wait(BotConfig.AimSeconds)
	if not stillTurn(tank, turn) then
		return
	end
	landed[tank] = nil
	local ok, reason = Loader.TurnService:Fire(tank, weapon.id, tank.angle, tank.power)
	if not ok then
		log:Warn("bot shot refused: %s", tostring(reason))
		return
	end
	watchMiss(tank, turn)
end

function BotService:Init() end

function BotService:Start()
	RunService.Heartbeat:Connect(function()
		frameNumber += 1
	end)
	GameEvents.TankHit:Connect(onTankHit)
end

return BotService
