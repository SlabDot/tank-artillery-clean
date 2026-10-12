--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Match.ArenaConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.Match.TankConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local function aimY(tank: PlanCore.SimTank): number
	return tank.y + TankConfig.BodySize.Y / 2
end

local function sniffed(ctx: Ctx, x: number, y: number): PlanCore.SimTank?
	local best: PlanCore.SimTank? = nil
	local bestDistance = ctx.tune.sniffRange
	for _, tank in ctx.tanks do
		local distance = math.sqrt((tank.x - x) ^ 2 + (aimY(tank) - y) ^ 2)
		if PlanCore.IsEnemy(ctx, tank) and aimY(tank) < y and distance <= bestDistance then
			best, bestDistance = tank, distance
		end
	end
	return best
end

-- The first sample of the fall from the apex where an enemy is within sniffing range, and that enemy.
local function sniffSample(ctx: Ctx, fall: Shot): (number?, PlanCore.SimTank?)
	for index = 2, #fall.samples - 1 do
		local point = fall.samples[index]
		local enemy = sniffed(ctx, point[1], point[2])
		if enemy then
			return index, enemy
		end
	end
	return nil, nil
end

local function correction(ctx: Ctx, shot: Shot, target: PlanCore.SimTank): number
	local gravity = ArenaConfig.Gravity
	local drop = shot.impactY - aimY(target)
	if drop <= 0 then
		return 0
	end
	local seconds = (shot.vy + math.sqrt(shot.vy * shot.vy + 2 * gravity * drop)) / gravity
	local windAccel = ctx.input.wind * ArenaConfig.WindAcceleration
	local wanted = (target.x - shot.impactX - windAccel * seconds * seconds / 2) / seconds
	return math.clamp(wanted - shot.vx, -ctx.tune.maxCorrection, ctx.tune.maxCorrection)
end

local function continueFrom(shot: Shot, ctx: Ctx, extra: { [string]: any }?): Ballistics.FlyOptions
	local options: Ballistics.FlyOptions = {
		x = shot.impactX,
		y = shot.impactY,
		vx = shot.vx,
		vy = shot.vy,
		wind = ctx.input.wind,
		targets = {},
	}
	for key, value in extra or {} do
		(options :: any)[key] = value
	end
	return options
end

-- Falls from the apex; once an enemy is close below, it turns toward them once. The projectile's variant is
-- the sample where that turn starts, so clients perk the puppy up at the right moment.
return function(ctx: Ctx)
	local options = PlanCore.Muzzle(ctx, 0, { stopAtApex = true })
	PlanCore.Fly(ctx, options, "Shell", function(inner: Ctx, apex: Shot, projectile: PlanCore.Projectile)
		if apex.kind ~= "Apex" then
			PlanCore.Impact(inner, apex, 1)
			return
		end
		local fall = continueFrom(apex, inner, { targets = PlanCore.Targets(inner) })
		local index, enemy = sniffSample(inner, Ballistics.Fly(inner.heights, fall))
		if not index or not enemy then
			PlanCore.Extend(inner, projectile, continueFrom(apex, inner), PlanCore.ImpactFn(1))
			return
		end
		-- One step short of a sample boundary, or the timeout would repeat that sample and stall the shell.
		local steps = (index - 1) * ArenaConfig.SampleEvery - 0.5
		local sniff = continueFrom(apex, inner, { maxSeconds = steps * ArenaConfig.SimStep })
		PlanCore.Extend(inner, projectile, sniff, function(turnCtx: Ctx, shot: Shot, puppy: PlanCore.Projectile)
			local target = PlanCore.Tank(turnCtx, enemy.userId)
			if shot.kind ~= "Timeout" or not target then
				PlanCore.Impact(turnCtx, shot, 1)
				return
			end
			puppy.variant = #puppy.samples
			local turned = continueFrom(shot, turnCtx, { vx = shot.vx + correction(turnCtx, shot, target) })
			PlanCore.Extend(turnCtx, puppy, turned, PlanCore.ImpactFn(1))
		end)
	end)
end
