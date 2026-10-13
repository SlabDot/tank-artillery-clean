--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

type Swim = { samples: { { number } }, endX: number, hitId: number? }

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
		if nextX < 0 or nextX > Terrain.Width(ctx.heights) or PlanCore.Surface(ctx, nextX) < y + tune.tunnel then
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
		local startX = math.clamp(shot.impactX, 0, Terrain.Width(inner.heights))
		local y = math.max(ArenaConfig.MinHeight, PlanCore.Surface(inner, startX) - tune.depth)
		local path = swim(inner, startX, y, PlanCore.Direction(shot, inner.input.angle))
		PlanCore.Follow(inner, path.samples, "Burrow", function()
			PlanCore.Blast(inner, {
				x = path.endX,
				y = PlanCore.Surface(inner, path.endX),
				directId = path.hitId,
			})
		end)
	end)
end
