--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Match.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local TankConfig = require(ReplicatedStorage.Shared.Config.Match.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Match.Terrain)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

type Tunnel = { samples: { { number } }, endX: number, endY: number, hitId: number? }

-- Ground this far above the drill still counts as being inside it, so grazing a crest does not end the tunnel.
local EMERGE_MARGIN = 0.5

local function struck(ctx: Ctx, x: number, y: number): number?
	local radius = TankConfig.HitRadius
	for _, target in PlanCore.Targets(ctx) do
		local dx, dy = x - target.x, y - target.y
		if dx * dx + dy * dy <= radius * radius then
			return target.id
		end
	end
	return nil
end

-- Straight on at the arrival angle until the length runs out, it hits a tank, it reaches the floor,
-- or it comes out of the ground again.
local function drill(ctx: Ctx, shot: Shot): Tunnel
	local tune = ctx.tune
	local dt = ArenaConfig.SimStep
	local speed = math.sqrt(shot.vx * shot.vx + shot.vy * shot.vy)
	local vx, vy = shot.vx / speed * tune.speed, shot.vy / speed * tune.speed
	local x, y = shot.impactX, shot.impactY
	local samples = { { x, y } }
	local hitId: number? = nil
	local steps = math.max(1, math.floor(tune.length / tune.speed / dt))
	for step = 1, steps do
		local nextX, nextY = x + vx * dt, y + vy * dt
		if nextX < 0 or nextX > Terrain.Width() or nextY < ArenaConfig.MinHeight then
			break
		end
		x, y = nextX, nextY
		hitId = struck(ctx, x, y)
		if hitId or y > PlanCore.Surface(ctx, x) + EMERGE_MARGIN then
			break
		end
		if step % ArenaConfig.SampleEvery == 0 then
			table.insert(samples, { x, y })
		end
	end
	table.insert(samples, { x, y })
	return { samples = samples, endX = x, endY = y, hitId = hitId }
end

-- Clients draw the tunnel along the "Bore" path; the ground above it stays whole, since a heightmap holds no caves.
return function(ctx: Ctx)
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		local speed = math.sqrt(shot.vx * shot.vx + shot.vy * shot.vy)
		if not PlanCore.Grounded(inner, shot) or speed < 1e-3 then
			return
		end
		local tunnel = drill(inner, shot)
		PlanCore.Follow(inner, tunnel.samples, "Bore", function()
			local x, y = tunnel.endX, tunnel.endY
			if tunnel.hitId then
				x, y = PlanCore.OnHull(inner, tunnel.hitId, x, y)
			end
			PlanCore.Blast(inner, { x = x, y = y, directId = tunnel.hitId })
		end)
	end)
end
