--!strict

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local MIN_ROLL_SECONDS = 0.1

-- "Snooze": a roller that runs out its fuse at the bottom of a dip (the ground at least `snoozeDepth` higher
-- `snoozeReach` studs to each side of where it stopped) blows with its radius times `snoozeRadiusMul`.
local function snoozing(ctx: Ctx, path: GroundMotion.Path): boolean
	local tune = ctx.tune
	if not tune.snoozeRadiusMul or path.hitId or path.out then
		return false
	end
	local floor = PlanCore.Surface(ctx, path.endX) + tune.snoozeDepth
	return PlanCore.Surface(ctx, path.endX - tune.snoozeReach) >= floor
		and PlanCore.Surface(ctx, path.endX + tune.snoozeReach) >= floor
end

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
			if snoozing(inner, path) then
				PlanCore.Blast(inner, {
					x = path.endX,
					y = path.endY,
					bonus = bonus,
					radiusMul = tune.snoozeRadiusMul,
					fx = { snooze = true },
				})
				return
			end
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
