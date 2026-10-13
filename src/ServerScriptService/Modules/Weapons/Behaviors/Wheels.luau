--!strict

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local LEFT_WHEEL = 1
local RIGHT_WHEEL = 2
local LATE_WHEEL = 3

local function drive(ctx: Ctx, x: number, dir: number, variant: number)
	local tune = ctx.tune
	local path = PlanCore.Skim(ctx, x, dir, tune.speed * tune.seconds, tune.speed)
	PlanCore.Follow(ctx, path.samples, "Wheel", function()
		PlanCore.Blast(ctx, {
			x = path.endX,
			y = path.endY,
			share = tune.share,
			directId = path.hitId,
			fx = { wheel = variant },
		})
	end, variant)
end

-- Orange drives left, cyan right; purple waits, then follows the shot's own direction on the ground as it is then.
return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind == "Tank" then
			PlanCore.Impact(inner, shot, 1)
			return
		end
		if shot.kind ~= "Terrain" then
			return
		end
		local dir = PlanCore.Direction(shot, inner.input.angle)
		local x = math.clamp(shot.impactX, 0, Terrain.Width(inner.heights))
		drive(inner, x, -1, LEFT_WHEEL)
		drive(inner, x, 1, RIGHT_WHEEL)
		local y = PlanCore.Surface(inner, x) + WeaponConfig.SurfaceLift
		PlanCore.Follow(inner, GroundMotion.Hold(x, y, tune.wait), "Wheel", function()
			drive(inner, x, dir, LATE_WHEEL)
		end, LATE_WHEEL)
	end)
end
