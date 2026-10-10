--!strict
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx

return function(ctx: Ctx)
	for index = 1, ctx.tune.count do
		PlanCore.At(ctx, (index - 1) * ctx.tune.gap, function()
			PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", PlanCore.ImpactFn(ctx.tune.share), index)
		end)
	end
end
