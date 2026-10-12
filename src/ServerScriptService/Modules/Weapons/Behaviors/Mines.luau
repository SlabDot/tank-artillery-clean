--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local function enemyNear(ctx: Ctx, x: number, y: number, radius: number): boolean
	for _, tank in ctx.tanks do
		if PlanCore.IsEnemy(ctx, tank) and (tank.x - x) ^ 2 + (tank.y - y) ^ 2 <= radius * radius then
			return true
		end
	end
	return false
end

return function(ctx: Ctx)
	local tune = ctx.tune
	local function settle(inner: Ctx, mine: Shot, projectile: PlanCore.Projectile)
		if mine.kind ~= "Terrain" then
			PlanCore.Impact(inner, mine, tune.share)
			return
		end
		local x, y = PlanCore.Rest(inner, mine)
		local wait = if enemyNear(inner, x, y, tune.trigger) then tune.armSeconds else tune.timeout
		PlanCore.Follow(inner, GroundMotion.Hold(x, y, wait), "Mine", function()
			PlanCore.Blast(inner, {
				x = x,
				y = PlanCore.Surface(inner, x),
				share = tune.share,
				craterMul = tune.craterMul,
			})
		end, projectile.variant)
	end
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			PlanCore.Impact(inner, shot, tune.share)
			return
		end
		local x, y = PlanCore.Rest(inner, shot)
		local hop = tune.hopSeconds
		for index = 1, tune.count do
			local goal = x + (index - (tune.count + 1) / 2) * tune.spacing
			PlanCore.Fly(inner, {
				x = x,
				y = y + WeaponConfig.SurfaceLift,
				vx = (goal - x) / hop,
				vy = ArenaConfig.Gravity * hop / 2,
				wind = inner.input.wind,
				windMul = 0,
				targets = {},
				ignoreId = shot.hitId,
				graceSeconds = ArenaConfig.ShooterGraceSeconds,
			}, "Mine", settle, index)
		end
	end)
end
