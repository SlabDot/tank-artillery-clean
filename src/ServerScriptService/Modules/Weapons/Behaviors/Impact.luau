--!strict
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx

return function(ctx: Ctx)
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx, 0, { windMul = ctx.tune.windMul }), "Shell", PlanCore.ImpactFn(1))
end
