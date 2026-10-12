--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local Terrain = require(ReplicatedStorage.Shared.Util.Match.Terrain)
local GroundMotion = require(script.Parent.Parent.GroundMotion)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

-- A slider races along the surface and each blast goes off as it reaches the next tooth; `notchMul`
-- (default 1) shrinks the craters into shallow notches.
return function(ctx: Ctx)
	local tune = ctx.tune
	local notch = tune.notchMul or 1
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		local dir = PlanCore.Direction(shot, inner.input.angle)
		PlanCore.Impact(inner, shot, tune.share, { x = 0, y = 0, craterMul = notch, fx = { tooth = 1 } })
		if shot.kind == "Out" then
			return
		end
		local x = math.clamp(shot.impactX, 0, Terrain.Width())
		local slider = GroundMotion.Skim(inner.heights, {
			x = x,
			dir = dir,
			distance = tune.step * (tune.count - 1),
			speed = tune.step / tune.gap,
		})
		PlanCore.Follow(inner, slider.samples, "Skim", function() end)
		for index = 1, tune.count - 1 do
			local toothX = x + dir * tune.step * index
			if toothX < 0 or toothX > Terrain.Width() then
				break
			end
			PlanCore.At(inner, tune.gap * index, function()
				PlanCore.Blast(inner, {
					x = toothX,
					y = PlanCore.Surface(inner, toothX),
					share = tune.share,
					craterMul = notch,
					fx = { tooth = index + 1 },
				})
			end)
		end
	end)
end
