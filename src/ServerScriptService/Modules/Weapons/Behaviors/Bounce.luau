--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Match.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

-- Reflects the landing velocity off the local slope; returns nil when the bounce is too weak to fly.
local function bounceOff(ctx: Ctx, shot: Shot, keep: number): (number?, number?)
	local run = ArenaConfig.ColumnWidth
	local x = shot.impactX
	local slope = (PlanCore.Surface(ctx, x + run) - PlanCore.Surface(ctx, x - run)) / (run * 2)
	local length = math.sqrt(slope * slope + 1)
	local nx, ny = -slope / length, 1 / length
	local along = shot.vx * nx + shot.vy * ny
	local vx = (shot.vx - 2 * along * nx) * keep
	local vy = (shot.vy - 2 * along * ny) * keep
	if math.sqrt(vx * vx + vy * vy) < WeaponConfig.BounceMinSpeed then
		return nil, nil
	end
	return vx, vy
end

-- `bounces` is the ground touch that explodes; every bounce before it moves the blast toward B.
return function(ctx: Ctx)
	local tune = ctx.tune
	local bounced = 0
	local function land(inner: Ctx, shot: Shot, projectile: PlanCore.Projectile)
		local vx, vy = nil, nil
		if shot.kind == "Terrain" and bounced < tune.bounces - 1 then
			vx, vy = bounceOff(inner, shot, tune.keep)
		end
		if not vx or not vy then
			local bonus = bounced / math.max(1, tune.bounces - 1)
			PlanCore.Impact(inner, shot, 1, { x = 0, y = 0, bonus = bonus, fx = { bounces = bounced } })
			return
		end
		bounced += 1
		local startY = math.max(shot.impactY, PlanCore.Surface(inner, shot.impactX)) + WeaponConfig.BounceLift
		PlanCore.Extend(inner, projectile, {
			x = shot.impactX,
			y = startY,
			vx = vx,
			vy = vy,
			wind = inner.input.wind,
			targets = {},
		}, land)
	end
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", land)
end
