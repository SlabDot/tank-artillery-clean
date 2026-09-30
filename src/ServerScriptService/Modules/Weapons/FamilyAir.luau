--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Ballistics)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local PlanCore = require(script.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local FamilyAir = {}

local function impact(share: number?): PlanCore.LandFn
	return function(ctx: Ctx, shot: Shot)
		PlanCore.Impact(ctx, shot, share)
	end
end

function FamilyAir.Impact(ctx: Ctx)
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx, 0, { windMul = ctx.tune.windMul }), "Shell", impact(1))
end

function FamilyAir.Spread(ctx: Ctx)
	local count = ctx.tune.count
	for index = 1, count do
		local offset = (index - (count + 1) / 2) * ctx.tune.spread
		PlanCore.Fly(ctx, PlanCore.Muzzle(ctx, offset), "Shell", impact(ctx.tune.share))
	end
end

function FamilyAir.Sequence(ctx: Ctx)
	for index = 1, ctx.tune.count do
		PlanCore.At(ctx, (index - 1) * ctx.tune.gap, function()
			PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", impact(ctx.tune.share))
		end)
	end
end

function FamilyAir.Mound(ctx: Ctx)
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		PlanCore.Impact(inner, shot, 1, { x = 0, y = 0, effect = "Mound" })
	end)
end

function FamilyAir.Float(ctx: Ctx)
	local tune = ctx.tune
	local options = PlanCore.Muzzle(ctx, 0, {
		gravityMul = tune.gravityMul,
		windMul = tune.windMul,
		hitRadius = tune.proximity,
		maxSeconds = tune.life,
		graceSeconds = tune.grace,
	})
	PlanCore.Fly(ctx, options, "Bubble", impact(1))
end

-- Reflects the landing velocity off the local slope; returns nil when the bounce is too weak to fly.
local function bounceOff(ctx: Ctx, shot: Shot, keep: number): (number?, number?)
	local run = ArenaConfig.ColumnWidth
	local x = shot.impactX
	local slope = (PlanCore.Surface(ctx, x + run) - PlanCore.Surface(ctx, x - run)) / (run * 2)
	local length = math.sqrt(slope * slope + 1)
	local nx, ny = -slope / length, 1 / length
	local along = shot.vx * nx + shot.vy * ny
	local vx = (shot.vx - 2 * along * nx) * keep
	local vy = (shot.vy - 2 * along * ny) * keep
	if math.sqrt(vx * vx + vy * vy) < WeaponConfig.BounceMinSpeed then
		return nil, nil
	end
	return vx, vy
end

function FamilyAir.Bounce(ctx: Ctx)
	local tune = ctx.tune
	local bounced = 0
	local function land(inner: Ctx, shot: Shot, projectile: PlanCore.Projectile)
		local vx, vy = nil, nil
		if shot.kind == "Terrain" and bounced < tune.bounces then
			vx, vy = bounceOff(inner, shot, tune.keep)
		end
		if not vx or not vy then
			PlanCore.Impact(inner, shot, 1, { x = 0, y = 0, bonus = bounced / math.max(1, tune.bounces) })
			return
		end
		bounced += 1
		local startY = math.max(shot.impactY, PlanCore.Surface(inner, shot.impactX)) + WeaponConfig.BounceLift
		PlanCore.Extend(inner, projectile, {
			x = shot.impactX,
			y = startY,
			vx = vx,
			vy = vy,
			wind = inner.input.wind,
			targets = {},
		}, land)
	end
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", land)
end

function FamilyAir.Pierce(ctx: Ctx)
	local tune = ctx.tune
	local skip: { [number]: boolean } = {}
	local pierced = {}
	local function land(inner: Ctx, shot: Shot, projectile: PlanCore.Projectile)
		local hitId = shot.hitId
		if shot.kind ~= "Tank" or not hitId or #pierced >= tune.pierces then
			PlanCore.Impact(inner, shot, 1, { x = 0, y = 0, skip = table.clone(skip), fx = { pierce = pierced } })
			return
		end
		table.insert(pierced, hitId)
		skip[hitId] = true
		PlanCore.Blast(inner, {
			x = shot.impactX,
			y = shot.impactY,
			shape = "Single",
			targetId = hitId,
			share = tune.pierceShare,
			bonus = 1,
			radiusMul = 0.4,
			craterMul = 0,
			effect = "None",
		})
		PlanCore.Extend(inner, projectile, {
			x = shot.impactX,
			y = shot.impactY,
			vx = shot.vx,
			vy = shot.vy,
			wind = inner.input.wind,
			targets = {},
			skip = skip,
		}, land)
	end
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx, 0, { skip = skip }), "Dart", land)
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

-- At the apex vy is zero, so the fall time to the target's height has a closed form.
local function correction(ctx: Ctx, shot: Shot, target: PlanCore.SimTank): number
	local gravity = ArenaConfig.Gravity
	local drop = shot.impactY - target.y
	if drop <= 0 then
		return 0
	end
	local seconds = math.sqrt(2 * drop / gravity)
	local windAccel = ctx.input.wind * ArenaConfig.WindAcceleration
	local wanted = (target.x - shot.impactX) / seconds - windAccel * seconds / 2
	return math.clamp(wanted - shot.vx, -ctx.tune.maxCorrection, ctx.tune.maxCorrection)
end

function FamilyAir.Seeker(ctx: Ctx)
	local options = PlanCore.Muzzle(ctx, 0, { stopAtApex = true })
	PlanCore.Fly(ctx, options, "Shell", function(inner: Ctx, shot: Shot, projectile: PlanCore.Projectile)
		local target = nearestEnemy(inner, shot.impactX)
		if shot.kind ~= "Apex" or not target then
			PlanCore.Impact(inner, shot, 1)
			return
		end
		PlanCore.Extend(inner, projectile, {
			x = shot.impactX,
			y = shot.impactY,
			vx = shot.vx + correction(inner, shot, target),
			vy = shot.vy,
			wind = inner.input.wind,
			targets = {},
		}, impact(1))
	end)
end

function FamilyAir.Splitter(ctx: Ctx)
	local tune = ctx.tune
	local options = PlanCore.Muzzle(ctx, 0, { stopAtApex = true })
	PlanCore.Fly(ctx, options, "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind ~= "Apex" then
			PlanCore.Impact(inner, shot, 1)
			return
		end
		for index = 1, tune.count do
			local offset = (index - (tune.count + 1) / 2) * tune.spreadSpeed
			PlanCore.Fly(inner, {
				x = shot.impactX,
				y = shot.impactY,
				vx = shot.vx + offset,
				vy = 0,
				wind = inner.input.wind,
				targets = {},
			}, "Pellet", impact(tune.share))
		end
	end)
end

function FamilyAir.Cone(ctx: Ctx)
	local input, tune, weapon = ctx.input, ctx.tune, ctx.weapon
	local mx, my = Ballistics.Muzzle(input.originX, input.originY, input.angle)
	local range = weapon.radius * input.blastMul
	local radians = math.rad(input.angle)
	local dx, dy = math.cos(radians), math.sin(radians)
	local carves = {}
	for index = 1, tune.puffs do
		local along = range * (0.35 + 0.65 * index / tune.puffs)
		table.insert(carves, { mx + dx * along, my + dy * along, weapon.crater * input.blastMul })
	end
	local seconds = WeaponConfig.Visuals.ConeSeconds
	local samples = {}
	local steps = math.max(2, math.floor(seconds / Ballistics.SampleSeconds) + 1)
	for index = 0, steps - 1 do
		local along = range * index / (steps - 1)
		table.insert(samples, { mx + dx * along, my + dy * along })
	end
	PlanCore.Follow(ctx, samples, "Cone", function()
		PlanCore.Blast(ctx, {
			x = mx,
			y = my,
			shape = "Cone",
			coneAngle = input.angle,
			coneHalf = tune.halfAngle,
			skip = { [input.shooterId] = true },
			craterMul = 0,
			effect = "None",
			carves = carves,
			fx = { cone = { x = mx, y = my, angle = input.angle, range = range, half = tune.halfAngle } },
		})
	end)
end

return FamilyAir
