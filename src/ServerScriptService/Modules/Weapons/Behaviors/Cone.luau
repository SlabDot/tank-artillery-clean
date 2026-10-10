--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Ballistics)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local GroundMotion = require(script.Parent.Parent.GroundMotion)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

-- How far a straight line of fire gets before the ground stops it, and whether the ground did.
local function reach(ctx: Ctx, x: number, y: number, bearing: number, range: number): (number, boolean)
	local radians = math.rad(bearing)
	local dx, dy = math.cos(radians), math.sin(radians)
	local width = Terrain.Width()
	local along = 0
	while along < range do
		local nextAlong = math.min(range, along + ArenaConfig.ColumnWidth)
		local px = x + dx * nextAlong
		if px < 0 or px > width then
			return along, false
		end
		if y + dy * nextAlong <= PlanCore.Surface(ctx, px) then
			return along, true
		end
		along = nextAlong
	end
	return range, false
end

local function inSight(ctx: Ctx, x: number, y: number, tank: PlanCore.SimTank): boolean
	local tx, ty = tank.x, tank.y + TankConfig.BodySize.Y / 2
	local distance = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
	local bearing = math.deg(math.atan2(ty - y, tx - x))
	local _, blocked = reach(ctx, x, y, bearing, math.max(0, distance - TankConfig.HitRadius))
	return not blocked
end

-- Power sets the reach and the ground stops the cloud; it leaves the ground as it was.
return function(ctx: Ctx)
	local input, tune, weapon = ctx.input, ctx.tune, ctx.weapon
	local mx, my = Ballistics.Muzzle(input.originX, input.originY, input.angle)
	local power = (input.power - TankConfig.PowerMin) / (TankConfig.PowerMax - TankConfig.PowerMin)
	local reachMul = tune.minRange + (1 - tune.minRange) * math.clamp(power, 0, 1)
	local range = weapon.radius * input.blastMul * reachMul
	local half = tune.halfAngle
	local rays = {}
	for index = 1, tune.rays do
		local bearing = input.angle - half + 2 * half * (index - 1) / math.max(1, tune.rays - 1)
		local length, grounded = reach(ctx, mx, my, bearing, range)
		local x = mx + math.cos(math.rad(bearing)) * length
		local y = my + math.sin(math.rad(bearing)) * length
		table.insert(rays, { x, y, if grounded then 1 else 0 })
	end
	local skip = { [input.shooterId] = true }
	for _, tank in ctx.tanks do
		if tank.alive and not inSight(ctx, mx, my, tank) then
			skip[tank.userId] = true
		end
	end
	-- The variant carries the aim so clients can turn the dragon head at the barrel to face it.
	local windUp = GroundMotion.Hold(mx, my, WeaponConfig.Visuals.ConeSeconds)
	PlanCore.Follow(ctx, windUp, "Cone", function()
		PlanCore.Blast(ctx, {
			x = mx,
			y = my,
			shape = "Cone",
			coneAngle = input.angle,
			coneHalf = half,
			radiusMul = reachMul,
			skip = skip,
			craterMul = 0,
			effect = "None",
			fx = { cone = { x = mx, y = my, angle = input.angle, range = range, half = half, rays = rays } },
		})
	end, input.angle)
end
