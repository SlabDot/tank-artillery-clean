--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local FieldConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FieldConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local Field = require("@game/ReplicatedStorage/Shared/Util/Match/Field")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local BlastOps = require("@game/ServerScriptService/Modules/Weapons/BlastOps")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")

local DROP_TOLERANCE = 0.5
local MAX_CONTINUES = 4
local MAX_EVENTS = 400

-- `pad` widens the tank's hitbox by that many studs for shells; `hitPad` (a bigger tank's own) for blasts too.
export type SimTank = {
	userId: number,
	team: number,
	x: number,
	y: number,
	health: number,
	armor: number,
	alive: boolean,
	pad: number?,
	hitPad: number?,
}

-- `variant` tells clients which look a projectile gets among its siblings (scoop flavour, wheel colour, ...).
export type Projectile =
	{ samples: { { number } }, flightSeconds: number, delay: number, kind: string, variant: number? }

-- `pickup` removes a collected bubble from the field; `repair` heals the shooter at that moment.
export type Op = {
	at: number,
	blast: BlastOps.Blast?,
	pull: BlastOps.Pull?,
	pickup: number?,
	repair: { userId: number, fraction: number }?,
}

type Pickup = { at: number, object: Field.Object }

export type Input = {
	weapon: WeaponConfig.Weapon,
	heights: Terrain.Heights,
	tanks: { SimTank },
	wind: number,
	shooterId: number,
	shooterTeam: number,
	teams: boolean,
	angle: number,
	power: number,
	originX: number,
	originY: number,
	blastMul: number,
	damageMul: number,
	-- BlastOps.Blast's team damage shares, set in team modes.
	friendly: { [number]: number }?,
	reflect: number?,
	field: { Field.Object }?,
	-- Forces a behaviour with several looks to one of them (the weapon preview shows each Variety ball in turn).
	variant: number?,
	-- The shooter's upgrade level of this weapon (1 when unknown).
	level: number?,
	-- The shooter's size when it is drawn bigger than a normal tank (a boss), so shots leave its longer barrel.
	scale: number?,
}

-- `variant` is the look current when the event was scheduled, restored while it runs, so a shot with several looks in
-- the air keeps each bounce, roll and blast on the look that started it.
type Event = { at: number, seq: number, run: () -> (), variant: number? }

export type Ctx = {
	input: Input,
	weapon: WeaponConfig.Weapon,
	tune: { [string]: number },
	heights: Terrain.Heights,
	tanks: { SimTank },
	now: number,
	seq: number,
	blasts: number,
	projectiles: { Projectile },
	ops: { Op },
	events: { Event },
	claimed: { [number]: boolean },
	pickups: { Pickup },
	-- Set by a behaviour that draws one of several looks (Variety's balls): every projectile and blast carries it.
	variant: number?,
	-- Scales every blast's share (a shot that fires several full projectiles at once).
	shareMul: number?,
}

export type Plan = { projectiles: { Projectile }, ops: { Op }, duration: number }

export type BlastSpec = {
	x: number,
	y: number,
	share: number?,
	-- 0..1 of the way from damage (A) to maxDamage (B).
	bonus: number?,
	directId: number?,
	radiusMul: number?,
	craterMul: number?,
	effect: BlastOps.Effect?,
	shape: BlastOps.Shape?,
	targetId: number?,
	skip: { [number]: boolean }?,
	stickTo: number?,
	inner: number?,
	coneAngle: number?,
	coneHalf: number?,
	carves: { { number } }?,
	fx: { [string]: any }?,
}

export type LandFn = (ctx: Ctx, shot: Ballistics.Shot, projectile: Projectile) -> ()

local PlanCore = {}

function PlanCore.New(input: Input): Ctx
	local tanks = {}
	for _, tank in input.tanks do
		table.insert(tanks, table.clone(tank))
	end
	return {
		input = input,
		weapon = input.weapon,
		tune = input.weapon.tune,
		heights = Terrain.Clone(input.heights),
		tanks = tanks,
		now = 0,
		seq = 0,
		blasts = 0,
		projectiles = {},
		ops = {},
		events = {},
		claimed = {},
		pickups = {},
	}
end

function PlanCore.At(ctx: Ctx, delay: number, run: () -> ())
	if #ctx.events >= MAX_EVENTS then
		return
	end
	ctx.seq += 1
	table.insert(ctx.events, { at = ctx.now + math.max(0, delay), seq = ctx.seq, run = run, variant = ctx.variant })
end

function PlanCore.Targets(ctx: Ctx): { Ballistics.Target }
	local targets = {}
	for _, tank in ctx.tanks do
		if tank.alive then
			table.insert(targets, { id = tank.userId, x = tank.x, y = tank.y, pad = tank.pad })
		end
	end
	return targets
end

function PlanCore.Tank(ctx: Ctx, userId: number?): SimTank?
	return BlastOps.Find(ctx.tanks :: any, userId) :: any
end

function PlanCore.IsEnemy(ctx: Ctx, tank: SimTank): boolean
	local input = ctx.input
	return tank.alive and tank.userId ~= input.shooterId and not (input.teams and tank.team == input.shooterTeam)
end

function PlanCore.Surface(ctx: Ctx, x: number): number
	return Terrain.HeightAt(ctx.heights, math.clamp(x, 0, Terrain.Width(ctx.heights)))
end

-- A shell stops once inside a tank's hit radius, which reaches above the roof; its blast belongs on the hull.
function PlanCore.OnHull(ctx: Ctx, userId: number?, x: number, y: number): (number, number)
	local tank = PlanCore.Tank(ctx, userId)
	if not tank then
		return x, y
	end
	local half = TankConfig.BodySize.X / 2
	return math.clamp(x, tank.x - half, tank.x + half), math.clamp(y, tank.y, tank.y + TankConfig.BodySize.Y)
end

function PlanCore.Direction(shot: Ballistics.Shot, fallback: number): number
	if math.abs(shot.vx) > 1e-3 then
		return math.sign(shot.vx)
	end
	return if fallback >= 90 then -1 else 1
end

function PlanCore.Record(ctx: Ctx, samples: { { number } }, kind: string, variant: number?): Projectile
	local projectile = {
		samples = samples,
		flightSeconds = Ballistics.Duration(samples),
		delay = ctx.now,
		kind = kind,
		variant = ctx.variant or variant,
	}
	table.insert(ctx.projectiles, projectile)
	return projectile
end

-- Records a ground path and calls `done` when clients finish drawing it.
function PlanCore.Follow(ctx: Ctx, samples: { { number } }, kind: string, done: () -> (), variant: number?): Projectile
	local projectile = PlanCore.Record(ctx, samples, kind, variant)
	PlanCore.At(ctx, projectile.flightSeconds, done)
	return projectile
end

local function pickUp(ctx: Ctx, object: Field.Object, at: number)
	table.insert(ctx.pickups, { at = at, object = object })
	local spec = Field.Spec(object.kind)
	local repair = if spec.healFraction then { userId = ctx.input.shooterId, fraction = spec.healFraction } else nil
	table.insert(ctx.ops, { at = at, pickup = object.id, repair = repair })
end

-- Gives a flight segment that starts at plan time `startAt` its view of the field.
local function attachField(ctx: Ctx, options: Ballistics.FlyOptions, startAt: number)
	local objects = ctx.input.field
	if not objects or #objects == 0 then
		return
	end
	local flight = Field.NewFlight(objects, ctx.claimed)
	flight.onPickup = function(object: Field.Object, seconds: number)
		pickUp(ctx, object, startAt + seconds)
	end
	options.field = flight
end

local function append(projectile: Projectile, samples: { { number } })
	table.move(samples, 2, #samples, #projectile.samples + 1, projectile.samples)
	projectile.flightSeconds = Ballistics.Duration(projectile.samples)
end

local function landAt(ctx: Ctx, projectile: Projectile): number
	return projectile.delay + projectile.flightSeconds - ctx.now
end

-- Earlier blasts may have dug away the ground this shell was about to hit, or killed its tank; then it flies on.
local function watchLanding(
	ctx: Ctx,
	projectile: Projectile,
	options: Ballistics.FlyOptions,
	shot: Ballistics.Shot,
	onLand: LandFn
)
	local continues = 0
	local function land()
		if shot.kind == "Swallowed" then
			return
		end
		local dropped = shot.kind == "Terrain" and shot.impactY > PlanCore.Surface(ctx, shot.impactX) + DROP_TOLERANCE
		local lost = shot.kind == "Tank" and PlanCore.Tank(ctx, shot.hitId) == nil
		if (dropped or lost) and continues < MAX_CONTINUES then
			continues += 1
			options.x, options.y, options.vx, options.vy = shot.impactX, shot.impactY, shot.vx, shot.vy
			options.graceSeconds = 0
			options.targets = PlanCore.Targets(ctx)
			attachField(ctx, options, projectile.delay + projectile.flightSeconds)
			shot = Ballistics.Fly(ctx.heights, options)
			append(projectile, shot.samples)
			PlanCore.At(ctx, landAt(ctx, projectile), land)
			return
		end
		onLand(ctx, shot, projectile)
	end
	PlanCore.At(ctx, landAt(ctx, projectile), land)
end

function PlanCore.Fly(
	ctx: Ctx,
	options: Ballistics.FlyOptions,
	kind: string,
	onLand: LandFn,
	variant: number?
): Projectile
	options.targets = PlanCore.Targets(ctx)
	attachField(ctx, options, ctx.now)
	local shot = Ballistics.Fly(ctx.heights, options)
	local projectile = PlanCore.Record(ctx, shot.samples, kind, variant)
	watchLanding(ctx, projectile, options, shot, onLand)
	return projectile
end

-- Keeps flying an existing projectile from where it is now (a bounce, a pierce, a mid-air correction).
function PlanCore.Extend(ctx: Ctx, projectile: Projectile, options: Ballistics.FlyOptions, onLand: LandFn)
	options.targets = PlanCore.Targets(ctx)
	attachField(ctx, options, projectile.delay + projectile.flightSeconds)
	local shot = Ballistics.Fly(ctx.heights, options)
	append(projectile, shot.samples)
	watchLanding(ctx, projectile, options, shot, onLand)
end

function PlanCore.Muzzle(ctx: Ctx, angleOffset: number?, options: { [string]: any }?): Ballistics.FlyOptions
	local input = ctx.input
	local angle = input.angle + (angleOffset or 0)
	local x, y = Ballistics.Muzzle(input.originX, input.originY, angle, input.scale)
	local vx, vy = Ballistics.Velocity(angle, input.power, ctx.weapon.speedMul)
	local fly: Ballistics.FlyOptions = {
		x = x,
		y = y,
		vx = vx,
		vy = vy,
		wind = input.wind,
		targets = {},
		ignoreId = input.shooterId,
		graceSeconds = ArenaConfig.ShooterGraceSeconds,
	}
	for key, value in options or {} do
		(fly :: any)[key] = value
	end
	return fly
end

-- Straight-down (or thrown) child shells ignore wind so drops land where the player can read them.
function PlanCore.Drop(ctx: Ctx, x: number, y: number): Ballistics.FlyOptions
	return {
		x = x,
		y = y,
		vx = 0,
		vy = -WeaponConfig.DropSpeed,
		wind = ctx.input.wind,
		windMul = 0,
		targets = {},
	}
end

-- Bubbles collected so far this shot. Damage bubbles keep the strongest, never multiplying together,
-- and a second Blast Bubble adds nothing. Approximation: they apply to every later blast of the shot.
local function bubbleEffects(ctx: Ctx): (number, number, number?)
	local damageMul, radiusMul, frost = 1, 1, nil
	for _, pickup in ctx.pickups do
		if pickup.at <= ctx.now then
			local spec = Field.Spec(pickup.object.kind)
			damageMul = math.max(damageMul, spec.damageMul or 1)
			radiusMul = math.max(radiusMul, spec.radiusMul or 1)
			frost = spec.moveMul or frost
		end
	end
	return math.min(damageMul, FieldConfig.MaxBubbleDamage), radiusMul, frost
end

local function withVariant(ctx: Ctx, fx: { [string]: any }?, variant: number): { [string]: any }
	local tagged: { [string]: any } = if fx then table.clone(fx) else {}
	tagged.variant = variant
	-- One of several projectiles fired at once, so clients draw each blast lighter.
	tagged.volley = ctx.shareMul ~= nil or nil
	return tagged
end

function PlanCore.Blast(ctx: Ctx, spec: BlastSpec)
	if ctx.blasts >= WeaponConfig.MaxBlasts then
		return
	end
	ctx.blasts += 1
	local weapon, input = ctx.weapon, ctx.input
	local share = (spec.share or 1) * (ctx.shareMul or 1)
	local bonus = math.clamp(spec.bonus or 0, 0, 1)
	local bubbleDamage, bubbleRadius, frost = bubbleEffects(ctx)
	local blast: BlastOps.Blast = {
		x = spec.x,
		y = spec.y,
		radius = weapon.radius * (spec.radiusMul or 1) * input.blastMul * bubbleRadius,
		crater = weapon.crater * (spec.craterMul or 1) * input.blastMul,
		damage = (weapon.damage + (weapon.maxDamage - weapon.damage) * bonus) * share * bubbleDamage,
		maxDamage = weapon.maxDamage * share * bubbleDamage,
		frost = frost,
		friendly = input.friendly,
		reflect = input.reflect,
		shooterId = input.shooterId,
		effect = spec.effect or "Carve",
		shape = spec.shape or "Circle",
		directId = spec.directId,
		targetId = spec.targetId,
		skip = spec.skip,
		stickTo = spec.stickTo,
		inner = spec.inner,
		coneAngle = spec.coneAngle,
		coneHalf = spec.coneHalf,
		carves = spec.carves,
		fx = if ctx.variant then withVariant(ctx, spec.fx, ctx.variant) else spec.fx,
	}
	BlastOps.Apply(ctx.heights, ctx.tanks :: any, blast, input.damageMul)
	table.insert(ctx.ops, { at = ctx.now, blast = blast })
end

-- The ordinary end of a shell: a blast where it stopped, direct on the tank it hit. A shell that left the
-- map makes none, or it would burst in the sky past the edge.
function PlanCore.Impact(ctx: Ctx, shot: Ballistics.Shot, share: number?, extra: BlastSpec?)
	if shot.kind == "Out" then
		return
	end
	local spec: BlastSpec = extra or { x = 0, y = 0 }
	spec.x, spec.y = shot.impactX, shot.impactY
	spec.share = share or spec.share
	if shot.kind == "Tank" then
		spec.directId = shot.hitId
		spec.x, spec.y = PlanCore.OnHull(ctx, shot.hitId, shot.impactX, shot.impactY)
	end
	PlanCore.Blast(ctx, spec)
end

function PlanCore.ImpactFn(share: number?, extra: BlastSpec?): LandFn
	return function(ctx: Ctx, shot: Ballistics.Shot)
		PlanCore.Impact(ctx, shot, share, if extra then table.clone(extra) else nil)
	end
end

function PlanCore.Inside(ctx: Ctx, x: number): boolean
	return x >= 0 and x <= Terrain.Width(ctx.heights)
end

-- Where a landed shell rests: on the hull of the tank it hit, or on the ground.
function PlanCore.Rest(ctx: Ctx, shot: Ballistics.Shot): (number, number)
	if shot.kind == "Tank" then
		return PlanCore.OnHull(ctx, shot.hitId, shot.impactX, shot.impactY)
	end
	local x = math.clamp(shot.impactX, 0, Terrain.Width(ctx.heights))
	return x, math.max(shot.impactY, PlanCore.Surface(ctx, x))
end

-- Anything but a clean ground landing just blows where it stopped; returns whether it landed on the ground.
function PlanCore.Grounded(ctx: Ctx, shot: Ballistics.Shot, share: number?): boolean
	if shot.kind == "Terrain" then
		return true
	end
	PlanCore.Impact(ctx, shot, share)
	return false
end

function PlanCore.Line(fromX: number, fromY: number, toX: number, toY: number, seconds: number): { { number } }
	local steps = math.max(1, math.ceil(seconds / Ballistics.SampleSeconds))
	local samples = {}
	for index = 0, steps do
		local t = index / steps
		table.insert(samples, { fromX + (toX - fromX) * t, fromY + (toY - fromY) * t })
	end
	return samples
end

function PlanCore.Skim(ctx: Ctx, x: number, dir: number, distance: number, speed: number): GroundMotion.Path
	return GroundMotion.Skim(ctx.heights, {
		x = x,
		dir = dir,
		distance = distance,
		speed = speed,
		targets = PlanCore.Targets(ctx),
	})
end

function PlanCore.PathEnd(ctx: Ctx, path: GroundMotion.Path, share: number?, bonus: number?)
	PlanCore.Blast(ctx, { x = path.endX, y = path.endY, share = share, bonus = bonus, directId = path.hitId })
end

function PlanCore.Pull(ctx: Ctx, pull: BlastOps.Pull)
	BlastOps.ApplyPull(ctx.heights, ctx.tanks :: any, pull)
	table.insert(ctx.ops, { at = ctx.now, pull = pull })
end

local function nextEvent(ctx: Ctx): Event?
	local bestIndex: number? = nil
	for index, event in ctx.events do
		local best = if bestIndex then ctx.events[bestIndex] else nil
		if not best or event.at < best.at or (event.at == best.at and event.seq < best.seq) then
			bestIndex = index
		end
	end
	return if bestIndex then table.remove(ctx.events, bestIndex) else nil
end

function PlanCore.Run(ctx: Ctx): Plan
	local handled = 0
	while handled < MAX_EVENTS do
		local event = nextEvent(ctx)
		if not event or event.at > WeaponConfig.MaxShotSeconds then
			break
		end
		handled += 1
		ctx.now = event.at
		ctx.variant = event.variant
		event.run()
	end

	-- Pickups are recorded at their flight time, which can be ahead of ops planned after them.
	local order: { [Op]: number } = {}
	for index, op in ctx.ops do
		order[op] = index
	end
	table.sort(ctx.ops, function(a: Op, b: Op): boolean
		if a.at ~= b.at then
			return a.at < b.at
		end
		return order[a] < order[b]
	end)

	local duration = 0
	for _, projectile in ctx.projectiles do
		duration = math.max(duration, projectile.delay + projectile.flightSeconds)
	end
	for _, op in ctx.ops do
		duration = math.max(duration, op.at)
	end
	return { projectiles = ctx.projectiles, ops = ctx.ops, duration = math.min(duration, WeaponConfig.MaxShotSeconds) }
end

return PlanCore
