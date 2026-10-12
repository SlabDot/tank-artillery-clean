--!strict

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Gum", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			PlanCore.Impact(inner, shot, 1)
			return
		end
		local x, y = PlanCore.Rest(inner, shot)
		local radius = tune.pullRadius * inner.input.blastMul
		PlanCore.Pull(inner, { x = x, radius = radius, distance = tune.pullDistance })
		PlanCore.Follow(inner, GroundMotion.Hold(x, y, tune.gap), "Gum", function()
			PlanCore.Blast(inner, {
				x = x,
				y = PlanCore.Surface(inner, x),
				directId = shot.hitId,
				fx = { pull = { x = x, radius = radius } },
			})
		end)
	end)
end
