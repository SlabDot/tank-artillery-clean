--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local GroundMotion = require(script.Parent.Parent.GroundMotion)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local MIN_ROLL_SECONDS = 0.1

-- The fuse starts at the first touch of the ground; an optional hop (`hop` = its upward speed) spends part of it.
return function(ctx: Ctx)
	local tune = ctx.tune
	local hop = tune.hop or 0
	local landedAt = 0

	local function roll(inner: Ctx, shot: Shot)
		if not PlanCore.Grounded(inner, shot) then
			return
		end
		local path = GroundMotion.Roll(inner.heights, {
			x = shot.impactX,
			vx = shot.vx * WeaponConfig.RollKeep,
			seconds = math.max(MIN_ROLL_SECONDS, tune.fuse - (inner.now - landedAt)),
			stopWhenSlow = tune.stopWhenSlow == 1,
			targets = PlanCore.Targets(inner),
		})
		PlanCore.Follow(inner, path.samples, "Roll", function()
			local bonus = if tune.fullSpeed > 0 then path.peakSpeed / tune.fullSpeed else 0
			PlanCore.PathEnd(inner, path, 1, bonus)
		end)
	end

	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot, projectile: PlanCore.Projectile)
		landedAt = inner.now
		if hop <= 0 or shot.kind ~= "Terrain" then
			roll(inner, shot)
			return
		end
		PlanCore.Extend(inner, projectile, {
			x = shot.impactX,
			y = PlanCore.Surface(inner, shot.impactX) + WeaponConfig.BounceLift,
			vx = shot.vx * WeaponConfig.RollKeep,
			vy = hop,
			wind = inner.input.wind,
			windMul = 0,
			targets = {},
		}, roll)
	end)
end
