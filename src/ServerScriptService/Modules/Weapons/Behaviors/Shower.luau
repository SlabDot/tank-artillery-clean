--!strict

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			return
		end
		local target = if shot.kind == "Tank" then PlanCore.Tank(inner, shot.hitId) else nil
		-- The shower is this weapon's direct-hit bonus, so the impact itself deals only A.
		local x, y = PlanCore.OnHull(inner, shot.hitId, shot.impactX, shot.impactY)
		local mark = if target then "Scribble" else "Wax"
		PlanCore.Blast(inner, { x = x, y = y, craterMul = tune.impactCrater, fx = { crayon = mark } })
		if not target then
			return
		end
		local scatter, lateness = tune.scatter or 0, tune.scatterDelay or 0
		for index = 1, tune.count do
			local even = x - tune.spread + 2 * tune.spread * (index - 1) / math.max(1, tune.count - 1)
			local dropX = even + (math.random() * 2 - 1) * scatter
			PlanCore.At(inner, tune.delay + math.random() * lateness, function()
				if not PlanCore.Inside(inner, dropX) then
					return
				end
				local options = PlanCore.Drop(inner, dropX, PlanCore.Surface(inner, dropX) + tune.height)
				local landing = PlanCore.ImpactFn(tune.showerShare, {
					x = 0,
					y = 0,
					radiusMul = tune.crayonRadius,
					craterMul = tune.crayonCrater,
					fx = { crayon = "Drop", colour = index },
				})
				PlanCore.Fly(inner, options, "Crayon", landing, index)
			end)
		end
	end)
end
