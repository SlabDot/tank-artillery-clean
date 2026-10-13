--!strict

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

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

local function contact(ctx: Ctx, userId: number, x: number, y: number, leg: number, shareMul: number?)
	PlanCore.Blast(ctx, {
		x = x,
		y = y,
		share = ctx.tune.share * (shareMul or 1),
		shape = "Single",
		targetId = userId,
		effect = "None",
		craterMul = 0,
		fx = { yoyo = leg },
	})
end

-- The yo-yo passes through tanks: each one it touches on a leg takes one contact hit, nothing explodes.
-- Returns whether the leg touched any tank.
local function sweep(ctx: Ctx, samples: { { number } }, leg: number, shareMul: number?): boolean
	local radius = TankConfig.HitRadius
	local hit: { [number]: boolean } = {}
	for index, point in samples do
		for _, target in PlanCore.Targets(ctx) do
			local dx, dy = point[1] - target.x, point[2] - target.y
			if target.id ~= ctx.input.shooterId and not hit[target.id] and dx * dx + dy * dy <= radius * radius then
				hit[target.id] = true
				local userId, x, y = target.id, point[1], point[2]
				PlanCore.At(ctx, (index - 1) * Ballistics.SampleSeconds, function()
					contact(ctx, userId, x, y, leg, shareMul)
				end)
			end
		end
	end
	return next(hit) ~= nil
end

local function append(samples: { { number } }, more: { { number } })
	table.move(more, 2, #more, #samples + 1, samples)
end

-- "Walk the dog", with a `missBonus` tune: when the out leg touched no tank (so the plain return, over the same
-- ground, could not either), the return rolls on past the landing spot by the same distance and back to it, and its
-- contact hits deal `missBonus` times as much. It still ends where it landed, where clients anchor the string.
local function walkTheDog(ctx: Ctx, back: { { number } }, dir: number)
	local tune = ctx.tune
	local home = back[#back]
	local past =
		GroundMotion.Skim(ctx.heights, { x = home[1], dir = dir, distance = tune.distance, speed = tune.speed })
	append(back, past.samples)
	append(back, reversed(past.samples))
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
		local dir = PlanCore.Direction(shot, inner.input.angle)
		local out = GroundMotion.Skim(inner.heights, {
			x = shot.impactX,
			dir = dir,
			distance = tune.distance,
			speed = tune.speed,
		})
		local outHit = sweep(inner, out.samples, OUT)
		local walk = tune.missBonus ~= nil and not outHit
		PlanCore.Follow(inner, out.samples, "Skim", function()
			local back = reversed(out.samples)
			if walk then
				walkTheDog(inner, back, -dir)
			end
			sweep(inner, back, BACK, if walk then tune.missBonus else nil)
			PlanCore.Follow(inner, back, "Skim", function() end, BACK)
		end, OUT)
	end)
end
