--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local TankConfig = require(ReplicatedStorage.Shared.Config.Match.TankConfig)
local GroundMotion = require(script.Parent.Parent.GroundMotion)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local OUT = 1
local BACK = 2

local function reversed(samples: { { number } }): { { number } }
	local flipped = table.create(#samples)
	for index = #samples, 1, -1 do
		table.insert(flipped, samples[index])
	end
	return flipped
end

local function contact(ctx: Ctx, userId: number, x: number, y: number, leg: number)
	PlanCore.Blast(ctx, {
		x = x,
		y = y,
		share = ctx.tune.share,
		shape = "Single",
		targetId = userId,
		effect = "None",
		craterMul = 0,
		fx = { yoyo = leg },
	})
end

-- The yo-yo passes through tanks: each one it touches on a leg takes one contact hit, nothing explodes.
local function sweep(ctx: Ctx, samples: { { number } }, leg: number)
	local radius = TankConfig.HitRadius
	local hit: { [number]: boolean } = {}
	for index, point in samples do
		for _, target in PlanCore.Targets(ctx) do
			local dx, dy = point[1] - target.x, point[2] - target.y
			if target.id ~= ctx.input.shooterId and not hit[target.id] and dx * dx + dy * dy <= radius * radius then
				hit[target.id] = true
				local userId, x, y = target.id, point[1], point[2]
				PlanCore.At(ctx, (index - 1) * Ballistics.SampleSeconds, function()
					contact(ctx, userId, x, y, leg)
				end)
			end
		end
	end
end

return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind == "Tank" and shot.hitId then
			local x, y = PlanCore.OnHull(inner, shot.hitId, shot.impactX, shot.impactY)
			contact(inner, shot.hitId, x, y, OUT)
			return
		end
		if shot.kind ~= "Terrain" then
			return
		end
		local out = GroundMotion.Skim(inner.heights, {
			x = shot.impactX,
			dir = PlanCore.Direction(shot, inner.input.angle),
			distance = tune.distance,
			speed = tune.speed,
		})
		sweep(inner, out.samples, OUT)
		PlanCore.Follow(inner, out.samples, "Skim", function()
			local back = reversed(out.samples)
			sweep(inner, back, BACK)
			PlanCore.Follow(inner, back, "Skim", function() end, BACK)
		end, OUT)
	end)
end
