--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local function chainTarget(ctx: Ctx, from: PlanCore.SimTank, range: number): PlanCore.SimTank?
	local best: PlanCore.SimTank? = nil
	local bestDistance = range
	for _, tank in ctx.tanks do
		local distance = math.sqrt((tank.x - from.x) ^ 2 + (tank.y - from.y) ^ 2)
		if tank ~= from and PlanCore.IsEnemy(ctx, tank) and distance <= bestDistance then
			best, bestDistance = tank, distance
		end
	end
	return best
end

local function zap(ctx: Ctx, tank: PlanCore.SimTank, share: number, bonus: number, fx: { [string]: any })
	PlanCore.Blast(ctx, {
		x = tank.x,
		y = tank.y,
		shape = "Single",
		targetId = tank.userId,
		share = share,
		bonus = bonus,
		radiusMul = 0.4,
		craterMul = 0,
		effect = "None",
		fx = fx,
	})
end

-- Only a tank hit does anything: the ground swallows the bug without a blast or a crater.
return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Bug", function(inner: Ctx, shot: Shot)
		local first = if shot.kind == "Tank" then PlanCore.Tank(inner, shot.hitId) else nil
		if not first then
			return
		end
		local hitX, hitY = PlanCore.OnHull(inner, first.userId, shot.impactX, shot.impactY)
		zap(inner, first, 1, 1, { zap = { hitX, hitY } })
		local second = if PlanCore.IsEnemy(inner, first) then chainTarget(inner, first, tune.range) else nil
		if not second then
			return
		end
		local fromX, fromY = first.x, first.y
		PlanCore.At(inner, tune.delay, function()
			if second.alive then
				zap(inner, second, tune.chainShare, 0, { chain = { fromX, fromY, second.x, second.y } })
			end
		end)
	end)
end
