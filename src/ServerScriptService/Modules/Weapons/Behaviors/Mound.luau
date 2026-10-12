--!strict

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			return
		end
		local x, y = PlanCore.Rest(inner, shot)
		PlanCore.Follow(inner, GroundMotion.Hold(x, y, tune.plantSeconds or 0), "Seed", function()
			PlanCore.Blast(inner, { x = x, y = y, directId = shot.hitId, effect = "Mound", fx = { roots = true } })
		end)
	end)
end
