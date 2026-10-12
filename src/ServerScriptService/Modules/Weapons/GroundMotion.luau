--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Match.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local TankConfig = require(ReplicatedStorage.Shared.Config.Match.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Match.Terrain)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)

export type Path = {
	samples: { { number } },
	endX: number,
	endY: number,
	hitId: number?,
	out: boolean,
	peakSpeed: number,
}

export type SkimOptions = {
	x: number,
	dir: number,
	distance: number,
	speed: number,
	-- Height above (or, negative, below) the surface the path follows.
	offset: number?,
	targets: { Ballistics.Target }?,
	skip: { [number]: boolean }?,
	-- Only compare x, for something moving under the ground.
	columnHit: boolean?,
}

export type RollOptions = {
	x: number,
	vx: number,
	seconds: number,
	stopWhenSlow: boolean,
	targets: { Ballistics.Target },
}

local GroundMotion = {}

local function touching(
	targets: { Ballistics.Target }?,
	skip: { [number]: boolean }?,
	x: number,
	y: number,
	columnOnly: boolean?
): number?
	if not targets then
		return nil
	end
	local radius = TankConfig.HitRadius
	for _, target in targets do
		if not (skip and skip[target.id]) then
			local dx = x - target.x
			local dy = if columnOnly then 0 else y - target.y
			if dx * dx + dy * dy <= radius * radius then
				return target.id
			end
		end
	end
	return nil
end

local function finish(samples: { { number } }, x: number, y: number, hitId: number?, out: boolean, peak: number): Path
	table.insert(samples, { x, y })
	return { samples = samples, endX = x, endY = y, hitId = hitId, out = out, peakSpeed = peak }
end

-- Constant speed along the surface, climbing anything, until it has gone `distance` or touches a tank.
function GroundMotion.Skim(heights: Terrain.Heights, options: SkimOptions): Path
	local dt = ArenaConfig.SimStep
	local offset = options.offset or WeaponConfig.SurfaceLift
	local width = Terrain.Width()
	local x = options.x
	local y = Terrain.HeightAt(heights, x) + offset
	local samples = { { x, y } }
	local steps = math.max(1, math.floor(options.distance / math.max(options.speed, 1) / dt))
	for step = 1, steps do
		local nextX = x + options.dir * options.speed * dt
		if nextX < 0 or nextX > width then
			return finish(samples, math.clamp(nextX, 0, width), y, nil, true, options.speed)
		end
		x = nextX
		y = Terrain.HeightAt(heights, x) + offset
		local hitId = touching(options.targets, options.skip, x, y, options.columnHit)
		if hitId then
			return finish(samples, x, y, hitId, false, options.speed)
		end
		if step % ArenaConfig.SampleEvery == 0 then
			table.insert(samples, { x, y })
		end
	end
	return finish(samples, x, y, nil, false, options.speed)
end

-- Rolls under gravity along the slope with drag, until the fuse ends, it stops, or it touches a tank.
function GroundMotion.Roll(heights: Terrain.Heights, options: RollOptions): Path
	local dt = ArenaConfig.SimStep
	local run = ArenaConfig.ColumnWidth
	local lift = WeaponConfig.SurfaceLift
	local width = Terrain.Width()
	local pull = ArenaConfig.Gravity * WeaponConfig.RollGravityMul
	local x, vx = options.x, options.vx
	local y = Terrain.HeightAt(heights, x) + lift
	local samples = { { x, y } }
	local peak = math.abs(vx)
	local steps = math.max(1, math.floor(options.seconds / dt))
	for step = 1, steps do
		local slope = (Terrain.HeightAt(heights, x + run) - Terrain.HeightAt(heights, x - run)) / (run * 2)
		vx += -pull * slope / math.sqrt(1 + slope * slope) * dt
		local drag = WeaponConfig.RollFriction * dt
		vx = if math.abs(vx) <= drag then 0 else vx - math.sign(vx) * drag
		peak = math.max(peak, math.abs(vx))
		local nextX = x + vx * dt
		if nextX < 0 or nextX > width then
			return finish(samples, math.clamp(nextX, 0, width), y, nil, true, peak)
		end
		x = nextX
		y = Terrain.HeightAt(heights, x) + lift
		local hitId = touching(options.targets, nil, x, y, false)
		if hitId then
			return finish(samples, x, y, hitId, false, peak)
		end
		local settled = step * dt > WeaponConfig.RollMinSeconds and math.abs(vx) < WeaponConfig.RollStopSpeed
		if options.stopWhenSlow and settled then
			return finish(samples, x, y, nil, false, peak)
		end
		if step % ArenaConfig.SampleEvery == 0 then
			table.insert(samples, { x, y })
		end
	end
	return finish(samples, x, y, nil, false, peak)
end

-- A path that sits still, so clients can draw something waiting (goo, a mine, a pod) for `seconds`.
function GroundMotion.Hold(x: number, y: number, seconds: number): { { number } }
	local samples = {}
	for _ = 1, math.max(2, math.floor(seconds / Ballistics.SampleSeconds) + 1) do
		table.insert(samples, { x, y })
	end
	return samples
end

return GroundMotion
