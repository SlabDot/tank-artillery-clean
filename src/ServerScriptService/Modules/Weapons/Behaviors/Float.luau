--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local TankConfig = require(ReplicatedStorage.Shared.Config.Match.TankConfig)
local GroundMotion = require(script.Parent.Parent.GroundMotion)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local function enemyNear(ctx: Ctx, x: number, y: number, radius: number): boolean
	for _, tank in ctx.tanks do
		local dx, dy = tank.x - x, tank.y + TankConfig.BodySize.Y / 2 - y
		if PlanCore.IsEnemy(ctx, tank) and dx * dx + dy * dy <= radius * radius then
			return true
		end
	end
	return false
end

-- Turns are frozen while a shot plays, so "an enemy comes close" means one is already in range once it arms.
return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			return
		end
		local x, y = PlanCore.Rest(inner, shot)
		y += tune.hover
		local wait = if enemyNear(inner, x, y, tune.trigger) then tune.armSeconds else tune.timeout
		PlanCore.Follow(inner, GroundMotion.Hold(x, y, wait), "Bubble", function()
			PlanCore.Blast(inner, { x = x, y = y, craterMul = 0, effect = "None", fx = { bubble = true } })
		end)
	end)
end
