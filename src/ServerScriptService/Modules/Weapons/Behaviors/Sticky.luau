--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local GroundMotion = require(script.Parent.Parent.GroundMotion)
local PlanCore = require(script.Parent.Parent.PlanCore)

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
