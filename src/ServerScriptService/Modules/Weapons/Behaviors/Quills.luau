--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local TankConfig = require(ReplicatedStorage.Shared.Config.Match.TankConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local SLOPE_STEP = 1

-- Degrees of the outward normal of whatever the porcupine struck: away from the tank's centre, or off the slope.
local function normalAngle(ctx: Ctx, shot: Shot, x: number, y: number): number
	local tank = if shot.kind == "Tank" then PlanCore.Tank(ctx, shot.hitId) else nil
	if tank then
		local dx, dy = x - tank.x, y - (tank.y + TankConfig.BodySize.Y / 2)
		return if dx * dx + dy * dy > 1e-3 then math.deg(math.atan2(dy, dx)) else 90
	end
	local rise = PlanCore.Surface(ctx, x + SLOPE_STEP) - PlanCore.Surface(ctx, x - SLOPE_STEP)
	return math.deg(math.atan2(2 * SLOPE_STEP, -rise))
end

-- Quills prick, they never dig: each tank takes one single-target poke, and clients spark every quill's end.
return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			return
		end
		local x, y = PlanCore.Rest(inner, shot)
		local skip = if shot.hitId then { [shot.hitId] = true } else nil
		if shot.hitId then
			PlanCore.Blast(inner, {
				x = x,
				y = y,
				share = tune.share,
				shape = "Single",
				targetId = shot.hitId,
				radiusMul = tune.quillRadiusMul,
				craterMul = 0,
				effect = "None",
				fx = { quill = true },
			})
		end
		local normal = normalAngle(inner, shot, x, y)
		local quilled: { [number]: boolean } = {}
		for index = 1, tune.quills do
			local angle = normal - tune.fan / 2 + tune.fan * (index - 1) / math.max(1, tune.quills - 1)
			local cos, sin = math.cos(math.rad(angle)), math.sin(math.rad(angle))
			PlanCore.Fly(inner, {
				x = x + cos * WeaponConfig.SurfaceLift,
				y = y + sin * WeaponConfig.SurfaceLift,
				vx = cos * tune.speed,
				vy = sin * tune.speed,
				wind = 0,
				targets = {},
				skip = skip,
				gravityMul = 0,
				maxDistance = tune.range,
			}, "Quill", function(last: Ctx, quill: Shot)
				local hitId = quill.hitId
				if quill.kind ~= "Tank" or not hitId or quilled[hitId] then
					return
				end
				quilled[hitId] = true
				local spotX, spotY = PlanCore.Rest(last, quill)
				PlanCore.Blast(last, {
					x = spotX,
					y = spotY,
					share = tune.quillShare,
					shape = "Single",
					targetId = hitId,
					radiusMul = tune.quillRadiusMul,
					craterMul = 0,
					effect = "None",
					fx = { quill = true },
				})
			end, index)
		end
	end)
end
