--!strict
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx

-- "Extra butter": with a `stackRadius` tune, a shell landing that close to an earlier one's landing deals
-- `stackBonus` more.
local function stackingImpact(landings: { number }): PlanCore.LandFn
	return function(ctx: Ctx, shot: Ballistics.Shot)
		local tune = ctx.tune
		local share = tune.share
		if shot.kind ~= "Out" then
			for _, x in landings do
				if math.abs(shot.impactX - x) <= tune.stackRadius then
					share *= 1 + tune.stackBonus
					break
				end
			end
			table.insert(landings, shot.impactX)
		end
		PlanCore.Impact(ctx, shot, share)
	end
end

return function(ctx: Ctx)
	local onLand = if ctx.tune.stackRadius then stackingImpact({}) else PlanCore.ImpactFn(ctx.tune.share)
	for index = 1, ctx.tune.count do
		PlanCore.At(ctx, (index - 1) * ctx.tune.gap, function()
			PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", onLand, index)
		end)
	end
end
