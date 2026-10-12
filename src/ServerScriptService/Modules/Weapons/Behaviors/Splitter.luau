--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

return function(ctx: Ctx)
	local tune = ctx.tune
	local options = PlanCore.Muzzle(ctx, 0, { stopAtApex = true })
	PlanCore.Fly(ctx, options, "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind ~= "Apex" then
			PlanCore.Impact(inner, shot, 1)
			return
		end
		-- `carry` is how much of the shell's sideways speed the pellets keep: low values drop them as a curtain.
		local carried = shot.vx * (tune.carry or 1)
		for index = 1, tune.count do
			local offset = (index - (tune.count + 1) / 2) * tune.spreadSpeed
			local landing = PlanCore.ImpactFn(tune.share, { x = 0, y = 0, fx = { pellet = index } })
			PlanCore.Fly(inner, {
				x = shot.impactX,
				y = shot.impactY,
				vx = carried + offset,
				vy = 0,
				wind = inner.input.wind,
				targets = {},
			}, "Pellet", landing, index)
		end
	end)
end
