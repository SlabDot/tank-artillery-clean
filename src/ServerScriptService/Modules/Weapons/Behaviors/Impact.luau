--!strict
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx

return function(ctx: Ctx)
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx, 0, { windMul = ctx.tune.windMul }), "Shell", PlanCore.ImpactFn(1))
end
