--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local GroundMotion = require(script.Parent.Parent.GroundMotion)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		PlanCore.Impact(inner, shot, tune.firstShare, { x = 0, y = 0, fx = { charge = 1 } })
		if shot.kind == "Out" then
			return
		end
		local skip = if shot.hitId then { [shot.hitId] = true } else nil
		PlanCore.Record(inner, GroundMotion.Hold(shot.impactX, shot.impactY, tune.gap), "Shell", 2)
		PlanCore.At(inner, tune.gap, function()
			PlanCore.Fly(inner, {
				x = shot.impactX,
				y = shot.impactY,
				vx = shot.vx,
				vy = shot.vy,
				wind = inner.input.wind,
				targets = {},
				skip = skip,
			}, "Shell", function(last: Ctx, second: Shot)
				PlanCore.Impact(last, second, tune.secondShare, {
					x = 0,
					y = 0,
					craterMul = tune.secondCraterMul,
					fx = { charge = 2 },
				})
			end, 2)
		end)
	end, 1)
end
