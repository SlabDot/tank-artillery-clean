--!strict
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot
type Tune = { [string]: number }

-- Each shot is one of four Variety balls, picked by weight, and does what its face says: red grins and chomps its way
-- to the nearest enemy, yellow is happy and bounces toward one leaving smiley pops, pink cries tears all the way
-- down, blue is angry and charges along the ground at one, shoving it back. At `partyLevel` every shot is all four.
-- `ctx.variant` rides on every projectile and blast so clients draw that ball.
local RED, YELLOW, PINK, BLUE = 1, 2, 3, 4
-- A ball flying in a party volley carries its variant plus this, so clients know it is part of one at any level.
local VOLLEY_LOOK = 4

local function pick(tune: Tune): number
	local weights = { tune.redWeight, tune.yellowWeight, tune.pinkWeight, tune.blueWeight }
	local total = 0
	for _, weight in weights do
		total += math.max(0, weight)
	end
	local roll = math.random() * total
	for variant, weight in weights do
		roll -= math.max(0, weight)
		if roll < 0 then
			return variant
		end
	end
	return RED
end

local function nearestEnemy(ctx: Ctx, x: number): PlanCore.SimTank?
	local best: PlanCore.SimTank? = nil
	for _, tank in ctx.tanks do
		if PlanCore.IsEnemy(ctx, tank) and (not best or math.abs(tank.x - x) < math.abs(best.x - x)) then
			best = tank
		end
	end
	return best
end

-- Toward the nearest enemy, or on the way it was already going.
local function towardEnemy(ctx: Ctx, x: number, fallback: number): number
	local enemy = nearestEnemy(ctx, x)
	if enemy and math.abs(enemy.x - x) > 1 then
		return math.sign(enemy.x - x)
	end
	return if fallback ~= 0 then math.sign(fallback) else 1
end

-- Red: lands with a chomp, then hops toward the nearest enemy and chomps again, `redBites` in all, eating a trench.
-- A bite on a tank goes to maxDamage and past it, and ends the meal.
local function chomper(ctx: Ctx, tune: Tune)
	local bites = 0
	local function land(inner: Ctx, shot: Shot, projectile: PlanCore.Projectile)
		if shot.kind == "Out" then
			return
		end
		bites += 1
		local bite = shot.kind == "Tank"
		local first = bites == 1
		PlanCore.Impact(inner, shot, if bite then tune.redBite elseif first then 1 else tune.redHopShare, {
			x = 0,
			y = 0,
			bonus = if bite then 1 else 0,
			radiusMul = if first or bite then 1 else tune.redHopRadius,
			fx = { bite = bite, chomp = bites },
		})
		if bite or bites >= tune.redBites then
			return
		end
		local enemy = nearestEnemy(inner, shot.impactX)
		if not enemy then
			return
		end
		local reach = math.min(math.abs(enemy.x - shot.impactX), tune.redHopReach)
		local vy = math.sqrt(2 * ArenaConfig.Gravity * tune.redHopHeight)
		local airtime = 2 * vy / ArenaConfig.Gravity
		-- From where it landed, not the floor of the crater it just bit, or the next hop ends in the crater wall.
		PlanCore.Extend(inner, projectile, {
			x = shot.impactX,
			y = math.max(shot.impactY, PlanCore.Surface(inner, shot.impactX)) + WeaponConfig.BounceLift,
			vx = towardEnemy(inner, shot.impactX, shot.vx) * reach / airtime,
			vy = vy,
			wind = 0,
			windMul = 0,
			targets = {},
			ignoreId = inner.input.shooterId,
		}, land)
	end
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", land)
end

-- Yellow: bounces `yellowBounces` times, each bounce turning `yellowSteer` of the way to a `yellowHopSpeed` hop at the
-- nearest enemy (so one that flew past hops back to its friend), leaving a little smiley pop behind; the last touch
-- (or a tank) is the real blast, stronger for every bounce before it.
local function bouncer(ctx: Ctx, tune: Tune)
	local bounced = 0
	local function land(inner: Ctx, shot: Shot, projectile: PlanCore.Projectile)
		local last = shot.kind ~= "Terrain" or bounced >= tune.yellowBounces - 1
		local kept = shot.vx * tune.yellowKeep
		local vx = kept + (towardEnemy(inner, shot.impactX, shot.vx) * tune.yellowHopSpeed - kept) * tune.yellowSteer
		local vy = math.abs(shot.vy) * tune.yellowKeep
		if not last and math.sqrt(vx * vx + vy * vy) < WeaponConfig.BounceMinSpeed then
			last = true
		end
		if last then
			local bonus = bounced / math.max(1, tune.yellowBounces - 1)
			PlanCore.Impact(inner, shot, 1, { x = 0, y = 0, bonus = bonus, fx = { bounces = bounced } })
			return
		end
		bounced += 1
		PlanCore.Blast(inner, {
			x = shot.impactX,
			y = shot.impactY,
			share = tune.yellowPopShare,
			radiusMul = tune.yellowPopRadius,
			craterMul = 0.3,
			fx = { smile = bounced },
		})
		PlanCore.Extend(inner, projectile, {
			x = shot.impactX,
			y = math.max(shot.impactY, PlanCore.Surface(inner, shot.impactX)) + WeaponConfig.BounceLift,
			vx = vx,
			vy = vy,
			wind = inner.input.wind,
			targets = {},
		}, land)
	end
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", land)
end

-- Pink: cries all the way: a tear drips from its arc every `pinkTearEvery` seconds (after `pinkTearStart`, at most
-- `pinkTears`), each a small splash where it lands, then a wide splash where the ball comes down.
local function crier(ctx: Ctx, tune: Tune)
	local input = ctx.input
	local ball = PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		PlanCore.Impact(inner, shot, tune.pinkSplashShare, {
			x = 0,
			y = 0,
			radiusMul = tune.pinkSplashRadius,
			craterMul = 0.6,
			fx = { splash = true },
		})
	end)
	local launchedAt = ctx.now
	local every = math.max(1, math.floor(tune.pinkTearEvery / Ballistics.SampleSeconds + 0.5))
	local first = math.floor(tune.pinkTearStart / Ballistics.SampleSeconds) + 1
	local tears = 0
	for index = first, #ball.samples - every, every do
		if tears >= tune.pinkTears then
			break
		end
		local here, ahead = ball.samples[index], ball.samples[index + 1]
		if not here or not ahead or here[2] < PlanCore.Surface(ctx, here[1]) + tune.pinkTearHeight then
			continue
		end
		tears += 1
		ctx.now = launchedAt + (index - 1) * Ballistics.SampleSeconds
		PlanCore.Fly(ctx, {
			x = here[1],
			y = here[2] - 0.6,
			vx = (ahead[1] - here[1]) / Ballistics.SampleSeconds * tune.pinkTearCarry,
			vy = -tune.pinkTearDrop,
			wind = input.wind,
			targets = {},
			ignoreId = input.shooterId,
		}, "Tear", PlanCore.ImpactFn(tune.pinkTearShare, {
			x = 0,
			y = 0,
			radiusMul = tune.pinkTearRadius,
			craterMul = 0.4,
			fx = { tear = tears },
		}))
	end
	ctx.now = launchedAt
end

-- Blue: lands and charges along the ground at the nearest enemy, faster the harder it came down. Ramming a tank
-- shoves it `blueShove` studs back; either way it blows, hotter the faster it went and wider the further it charged.
local function charger(ctx: Ctx, tune: Tune)
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if not PlanCore.Grounded(inner, shot) then
			return
		end
		local dir = towardEnemy(inner, shot.impactX, shot.vx)
		local speed = math.max(math.abs(shot.vx) * WeaponConfig.RollKeep, tune.blueChargeSpeed)
		local path = GroundMotion.Roll(inner.heights, {
			x = shot.impactX,
			vx = dir * speed,
			seconds = tune.blueFuse,
			stopWhenSlow = false,
			targets = PlanCore.Targets(inner),
		})
		PlanCore.Follow(inner, path.samples, "Roll", function()
			local charged = math.clamp(math.abs(path.endX - shot.impactX) / tune.blueRageDistance, 0, 1)
			PlanCore.Blast(inner, {
				x = path.endX,
				y = path.endY,
				bonus = path.peakSpeed / tune.blueFullSpeed,
				radiusMul = 1 + charged * tune.blueRage,
				directId = path.hitId,
				fx = { charge = charged, rammed = path.hitId ~= nil },
			})
			local rammed = if path.hitId then PlanCore.Tank(inner, path.hitId) else nil
			if rammed and rammed.alive then
				local shove = tune.blueShove
				PlanCore.Pull(inner, { x = rammed.x + dir * shove, radius = shove + 0.5, distance = shove })
			end
		end)
	end)
end

local function fire(ctx: Ctx, variant: number, tune: Tune, look: number?)
	ctx.variant = look or variant
	if variant == YELLOW then
		bouncer(ctx, tune)
	elseif variant == PINK then
		crier(ctx, tune)
	elseif variant == BLUE then
		charger(ctx, tune)
	else
		chomper(ctx, tune)
	end
end

-- The party pack: every ball at once, in a random order a moment apart, each a little off the aim. Launches start
-- at ctx.now and aim from ctx.input, so both are moved for each ball and put back after.
local function party(ctx: Ctx, tune: Tune)
	local input = ctx.input
	local angle, power = input.angle, input.power
	local order = { RED, YELLOW, PINK, BLUE }
	for index = #order, 2, -1 do
		local swap = math.random(index)
		order[index], order[swap] = order[swap], order[index]
	end
	ctx.shareMul = tune.partyShare
	for index, variant in order do
		ctx.now = (index - 1) * tune.partyStagger
		input.angle = angle + (math.random() * 2 - 1) * tune.partySpread
		local jitter = 1 + (math.random() * 2 - 1) * tune.partyPower
		input.power = math.clamp(power * jitter, TankConfig.PowerMin, TankConfig.PowerMax)
		fire(ctx, variant, tune, variant + VOLLEY_LOOK)
	end
	input.angle, input.power = angle, power
	ctx.now = 0
end

return function(ctx: Ctx)
	local tune = ctx.tune
	-- A forced variant 0 is the party pack, so the weapon preview can show it at any level.
	local forced = ctx.input.variant
	if forced == 0 or (not forced and (ctx.input.level or 1) >= (tune.partyLevel or math.huge)) then
		party(ctx, tune)
		return
	end
	fire(ctx, if forced and forced >= RED and forced <= BLUE then forced else pick(tune), tune)
end
