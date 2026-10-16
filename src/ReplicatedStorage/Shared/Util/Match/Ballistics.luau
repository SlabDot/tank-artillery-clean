--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Field = require("@game/ReplicatedStorage/Shared/Util/Match/Field")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")

-- `y` is the bottom of the tank's tracks; `pad` widens its hitbox by that many studs.
export type Target = { id: number, x: number, y: number, pad: number? }

export type Kind = "Terrain" | "Tank" | "Out" | "Apex" | "Timeout" | "Distance" | "Swallowed"

export type Shot = {
	-- Arena-local { x, y } every SampleEvery steps, starting at the launch point; the last entry is the end point.
	samples: { { number } },
	impactX: number,
	impactY: number,
	flightSeconds: number,
	kind: Kind,
	hitId: number?,
	vx: number,
	vy: number,
}

export type FlyOptions = {
	x: number,
	y: number,
	vx: number,
	vy: number,
	wind: number,
	targets: { Target },
	-- Not hittable until graceSeconds have passed, so a shell cannot hit its shooter at the muzzle.
	ignoreId: number?,
	graceSeconds: number?,
	skip: { [number]: boolean }?,
	gravityMul: number?,
	windMul: number?,
	maxSeconds: number?,
	maxDistance: number?,
	hitRadius: number?,
	stopAtApex: boolean?,
	ignoreTerrain: boolean?,
	-- Special objects the shell flies through; nil outside a match.
	field: Field.Flight?,
}

local Ballistics = {}

Ballistics.SampleSeconds = ArenaConfig.SimStep * ArenaConfig.SampleEvery

-- Clients play samples at a fixed rate, so a path always lasts exactly this long on screen.
function Ballistics.Duration(samples: { { number } }): number
	return math.max(0, #samples - 1) * Ballistics.SampleSeconds
end

-- Angle is degrees from the +X axis through +Y, so 0 fires right, 90 straight up, 180 left. `x`, `y` is the top of the
-- hull at the tank's centre; the barrel turns about the turret's pivot above and behind it. `scale` is a bigger tank's
-- size (a boss's).
function Ballistics.Muzzle(x: number, y: number, angle: number, scale: number?): (number, number)
	local size = scale or 1
	local radians = math.rad(angle)
	local facing = if angle > 90 then -1 else 1
	local pivotX, pivotY = x - facing * TankConfig.PivotBack * size, y + TankConfig.PivotLift * size
	local reach = (TankConfig.BarrelLength + TankConfig.MuzzleClearance) * size
	return pivotX + math.cos(radians) * reach, pivotY + math.sin(radians) * reach
end

function Ballistics.Velocity(angle: number, power: number, speedMul: number): (number, number)
	local radians = math.rad(angle)
	local speed = power * ArenaConfig.SpeedPerPower * speedMul
	return math.cos(radians) * speed, math.sin(radians) * speed
end

-- How far (x, y) is from a tank's hitbox (TankConfig.Hitbox), 0 inside it.
function Ballistics.HitboxDistance(target: Target, x: number, y: number): number
	local box = TankConfig.Hitbox
	local halfHeight = box.Height / 2
	local dx = math.max(math.abs(x - target.x) - box.HalfWidth, 0)
	local dy = math.max(math.abs(y - (target.y + halfHeight)) - halfHeight, 0)
	return math.max(0, math.sqrt(dx * dx + dy * dy) - (target.pad or 0))
end

local function struck(options: FlyOptions, x: number, y: number, elapsed: number): number?
	-- A weapon's own hitRadius widens (or narrows) the hitbox by how far it differs from the usual one.
	local pad = (options.hitRadius or TankConfig.HitRadius) - TankConfig.HitRadius
	local armed = elapsed >= (options.graceSeconds or 0)
	local skip = options.skip
	for _, target in options.targets do
		if (target.id ~= options.ignoreId or armed) and not (skip and skip[target.id]) then
			if Ballistics.HitboxDistance(target, x, y) <= pad then
				return target.id
			end
		end
	end
	return nil
end

-- Deterministic: the server uses the result as the truth and clients only animate its samples.
function Ballistics.Fly(heights: Terrain.Heights, options: FlyOptions): Shot
	local dt = ArenaConfig.SimStep
	local ax = options.wind * ArenaConfig.WindAcceleration * (options.windMul or 1)
	local ay = -ArenaConfig.Gravity * (options.gravityMul or 1)
	local width = Terrain.Width(heights)
	local floor = -TankConfig.KillFloorMargin
	local maxSteps = math.floor((options.maxSeconds or ArenaConfig.MaxFlightSeconds) / dt)
	local maxDistance = options.maxDistance
	local field = options.field

	local x, y, vx, vy = options.x, options.y, options.vx, options.vy
	local samples = { { x, y } }
	local steps = 0
	local travelled = 0
	local kind: Kind = "Timeout"
	local hitId: number? = nil

	while steps < maxSteps do
		steps += 1
		local rising = vy > 0
		local fx, fy = 0, 0
		if field then
			fx, fy = Field.Accel(field, x, y)
		end
		vx += (ax + fx) * dt
		vy += (ay + fy) * dt
		x += vx * dt
		y += vy * dt
		if field then
			local swallowed
			x, y, vx, vy, swallowed = Field.Touch(field, x, y, vx, vy, dt, steps * dt)
			if swallowed then
				kind = "Swallowed"
				break
			end
		end

		if x < 0 or x > width or y < floor then
			kind = "Out"
			break
		end
		hitId = struck(options, x, y, steps * dt)
		if hitId then
			kind = "Tank"
			break
		end
		if not options.ignoreTerrain and Terrain.IsSolid(heights, x, y) then
			kind = "Terrain"
			break
		end
		if options.stopAtApex and rising and vy <= 0 then
			kind = "Apex"
			break
		end
		if maxDistance then
			travelled += math.sqrt(vx * vx + vy * vy) * dt
			if travelled >= maxDistance then
				kind = "Distance"
				break
			end
		end

		if steps % ArenaConfig.SampleEvery == 0 then
			table.insert(samples, { x, y })
		end
	end

	table.insert(samples, { x, y })
	return {
		samples = samples,
		impactX = x,
		impactY = y,
		flightSeconds = Ballistics.Duration(samples),
		kind = kind,
		hitId = hitId,
		vx = vx,
		vy = vy,
	}
end

function Ballistics.Simulate(
	heights: Terrain.Heights,
	originX: number,
	originY: number,
	angle: number,
	power: number,
	speedMul: number,
	wind: number,
	targets: { Target },
	shooterId: number
): Shot
	local x, y = Ballistics.Muzzle(originX, originY, angle)
	local vx, vy = Ballistics.Velocity(angle, power, speedMul)
	return Ballistics.Fly(heights, {
		x = x,
		y = y,
		vx = vx,
		vy = vy,
		wind = wind,
		targets = targets,
		ignoreId = shooterId,
		graceSeconds = ArenaConfig.ShooterGraceSeconds,
	})
end

return Ballistics
