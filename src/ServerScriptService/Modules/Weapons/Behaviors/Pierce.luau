--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

-- Each tank it passes takes a single-target hit; the ground (or the last tank it may pierce) just stops it.
return function(ctx: Ctx)
	local tune = ctx.tune
	local skip: { [number]: boolean } = {}
	local pierced = 0
	local function land(inner: Ctx, shot: Shot, projectile: PlanCore.Projectile)
		local hitId = shot.hitId
		if shot.kind ~= "Tank" or not hitId then
			return
		end
		pierced += 1
		skip[hitId] = true
		local hullX, hullY = PlanCore.OnHull(inner, hitId, shot.impactX, shot.impactY)
		PlanCore.Blast(inner, {
			x = hullX,
			y = hullY,
			shape = "Single",
			targetId = hitId,
			share = tune.pierceShare,
			bonus = 1,
			radiusMul = 0.4,
			craterMul = 0,
			effect = "None",
		})
		if pierced >= tune.pierces then
			return
		end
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
