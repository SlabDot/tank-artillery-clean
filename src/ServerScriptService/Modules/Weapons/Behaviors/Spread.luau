--!strict
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx

return function(ctx: Ctx)
	local count = ctx.tune.count
	for index = 1, count do
		local offset = (index - (count + 1) / 2) * ctx.tune.spread
		local landing = PlanCore.ImpactFn(ctx.tune.share, { x = 0, y = 0, fx = { flavour = index } })
		PlanCore.Fly(ctx, PlanCore.Muzzle(ctx, offset), "Shell", landing, index)
	end
end
