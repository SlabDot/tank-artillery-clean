--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Ballistics)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

type Swim = { samples: { { number } }, endX: number, hitId: number? }

-- Samples per dig step: the tunnel groove opens behind the fin this often.
local DIG_STRIDE = 2

local function underTank(ctx: Ctx, x: number): number?
	for _, tank in ctx.tanks do
		if tank.alive and tank.userId ~= ctx.input.shooterId and math.abs(tank.x - x) <= TankConfig.HitRadius then
			return tank.userId
		end
	end
	return nil
end

-- Level under the landing point; it surfaces early where the ground drops below its depth or under a tank.
local function swim(ctx: Ctx, startX: number, y: number, dir: number): Swim
	local tune = ctx.tune
	local dt = ArenaConfig.SimStep
	local x = startX
	local samples = { { x, y } }
	local steps = math.max(1, math.floor(tune.distance / tune.speed / dt))
	local hitId: number? = nil
	for step = 1, steps do
		local nextX = x + dir * tune.speed * dt
		if nextX < 0 or nextX > Terrain.Width() or PlanCore.Surface(ctx, nextX) < y + tune.tunnel then
			break
		end
		x = nextX
		hitId = underTank(ctx, x)
		if hitId then
			break
		end
		if step % ArenaConfig.SampleEvery == 0 then
			table.insert(samples, { x, y })
		end
	end
	table.insert(samples, { x, y })
	return { samples = samples, endX = x, hitId = hitId }
end

return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if not PlanCore.Grounded(inner, shot) then
			return
		end
		local startX = math.clamp(shot.impactX, 0, Terrain.Width())
		local y = math.max(ArenaConfig.MinHeight, PlanCore.Surface(inner, startX) - tune.depth)
		local path = swim(inner, startX, y, PlanCore.Direction(shot, inner.input.angle))
		local radius = tune.tunnel * inner.input.blastMul
		PlanCore.Dig(inner, path.samples, DIG_STRIDE, function(x: number, depth: number): { { number } }
			return { { x, depth, radius } }
		end)
		PlanCore.Follow(inner, path.samples, "Burrow", function()
			PlanCore.Blast(inner, {
				x = path.endX,
				y = PlanCore.Surface(inner, path.endX),
				directId = path.hitId,
			})
		end)
	end)
end
