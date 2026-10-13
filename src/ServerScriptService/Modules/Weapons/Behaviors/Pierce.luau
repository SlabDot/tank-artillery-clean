--!strict

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

-- Each tank it passes takes a single-target hit; the ground (or the last tank it may pierce) just stops it. A dart
-- that went through a tank levels out (`pierceLift` of its downward speed), or it would dive into the ground behind
-- the first tank and never reach a second.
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
			vy = if shot.vy < 0 then shot.vy * (tune.pierceLift or 1) else shot.vy,
			wind = inner.input.wind,
			targets = {},
			skip = skip,
		}, land)
	end
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx, 0, { skip = skip }), "Dart", land)
end
