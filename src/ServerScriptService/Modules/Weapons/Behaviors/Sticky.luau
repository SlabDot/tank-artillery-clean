--!strict

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Goo", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			PlanCore.Impact(inner, shot, 1)
			return
		end
		local x, y = PlanCore.Rest(inner, shot)
		PlanCore.Follow(inner, GroundMotion.Hold(x, y, tune.fuse), "Goo", function()
			PlanCore.Blast(inner, { x = x, y = y, directId = shot.hitId, stickTo = shot.hitId, fx = { stuck = shot.hitId } })
		end)
	end)
end
