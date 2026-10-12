--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

-- The ring's edge sweeps from the hollow out to the radius over `seconds`; each tank it crosses is hit as
-- the edge reaches it, B at the hollow down to A at the radius. Nothing behind the edge hurts.
local function edgeHit(ctx: Ctx, userId: number, t: number)
	local tank = PlanCore.Tank(ctx, userId)
	if not tank then
		return
	end
	PlanCore.Blast(ctx, {
		x = tank.x,
		y = tank.y,
		shape = "Single",
		targetId = userId,
		bonus = 1 - t,
		radiusMul = 0,
		craterMul = 0,
		effect = "None",
		fx = { spook = 1 },
	})
end

return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Ghost", function(inner: Ctx, shot: Shot)
		local x, y = PlanCore.Rest(inner, shot)
		local hollow = tune.hollow * inner.input.blastMul
		local outer = inner.weapon.radius * inner.input.blastMul
		local span = math.max(outer - hollow, 1e-3)
		PlanCore.Blast(inner, {
			x = x,
			y = y,
			shape = "Single",
			radiusMul = 0,
			craterMul = 0,
			effect = "None",
			fx = { ring = { inner = hollow, outer = outer, seconds = tune.seconds } },
		})
		for _, tank in inner.tanks do
			local distance = math.sqrt((tank.x - x) ^ 2 + (tank.y - y) ^ 2)
			if tank.alive and distance >= hollow and distance <= outer then
				local t = (distance - hollow) / span
				local userId = tank.userId
				PlanCore.At(inner, t * tune.seconds, function()
					edgeHit(inner, userId, t)
				end)
			end
		end
	end)
end
