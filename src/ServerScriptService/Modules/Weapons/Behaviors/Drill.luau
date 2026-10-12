--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Match.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

-- The stack stands where it landed and sinks down its own shaft, each stamp going off as it reaches that depth.
return function(ctx: Ctx)
	local tune = ctx.tune
	local shaft = tune.shaftMul or 1
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		PlanCore.Impact(inner, shot, tune.share, { x = 0, y = 0, craterMul = shaft, fx = { stomp = 1 } })
		if shot.kind == "Out" then
			return
		end
		local x = shot.impactX
		local function depthOf(index: number): number
			return math.max(ArenaConfig.MinHeight, shot.impactY - tune.step * index)
		end
		local sinkSeconds = tune.gap * (tune.count - 1)
		local bottom = depthOf(tune.count - 1)
		PlanCore.Record(inner, PlanCore.Line(x, shot.impactY, x, bottom, sinkSeconds), "Bore")
		for index = 1, tune.count - 1 do
			local y = depthOf(index)
			PlanCore.At(inner, tune.gap * index, function()
				PlanCore.Blast(inner, { x = x, y = y, share = tune.share, craterMul = shaft, fx = { stomp = index + 1 } })
			end)
		end
	end)
end
