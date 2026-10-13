--!strict

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

-- How many teeth the slider reaches. With a `maxClimb` tune (rise over run) it stops at the first tooth whose stretch
-- of the ground, as it was before the first blast, climbs more steeply than that.
local function reach(ctx: Ctx, ground: Terrain.Heights, x: number, dir: number): number
	local tune = ctx.tune
	for index = 1, tune.count - 1 do
		local fromX, toX = x + dir * tune.step * (index - 1), x + dir * tune.step * index
		if toX < 0 or toX > Terrain.Width(ground) then
			return index - 1
		end
		local rise = Terrain.HeightAt(ground, toX) - Terrain.HeightAt(ground, math.clamp(fromX, 0, Terrain.Width(ground)))
		if tune.maxClimb and rise / tune.step > tune.maxClimb then
			return index - 1
		end
	end
	return tune.count - 1
end

-- A slider races along the surface and each blast goes off as it reaches the next tooth; `notchMul`
-- (default 1) shrinks the craters into shallow notches.
return function(ctx: Ctx)
	local tune = ctx.tune
	local notch = tune.notchMul or 1
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		local dir = PlanCore.Direction(shot, inner.input.angle)
		local ground = table.clone(inner.heights)
		PlanCore.Impact(inner, shot, tune.share, { x = 0, y = 0, craterMul = notch, fx = { tooth = 1 } })
		if shot.kind == "Out" then
			return
		end
		local x = math.clamp(shot.impactX, 0, Terrain.Width(inner.heights))
		local teeth = reach(inner, ground, x, dir)
		local slider = GroundMotion.Skim(inner.heights, {
			x = x,
			dir = dir,
			distance = tune.step * (if tune.maxClimb then teeth else tune.count - 1),
			speed = tune.step / tune.gap,
		})
		PlanCore.Follow(inner, slider.samples, "Skim", function() end)
		for index = 1, teeth do
			local toothX = x + dir * tune.step * index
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
