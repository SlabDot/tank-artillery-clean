--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)

export type Target = { id: number, x: number, y: number }

export type Shot = {
	-- Arena-local { x, y } every SampleEvery steps, starting at the muzzle; the last entry is the impact.
	samples: { { number } },
	impactX: number,
	impactY: number,
	flightSeconds: number,
	kind: "Terrain" | "Tank" | "Out",
	hitId: number?,
}

local Ballistics = {}

-- Angle is degrees from the +X axis through +Y, so 0 fires right, 90 straight up, 180 left.
function Ballistics.Muzzle(x: number, y: number, angle: number): (number, number)
	local radians = math.rad(angle)
	local reach = TankConfig.BarrelLength + TankConfig.MuzzleClearance
	return x + math.cos(radians) * reach, y + math.sin(radians) * reach
end

-- Deterministic: the server uses the result as the truth and clients only animate its samples.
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
	local radians = math.rad(angle)
	local speed = power * ArenaConfig.SpeedPerPower * speedMul
	local vx = math.cos(radians) * speed
	local vy = math.sin(radians) * speed
	local ax = wind * ArenaConfig.WindAcceleration
	local ay = -ArenaConfig.Gravity
	local dt = ArenaConfig.SimStep
	local hitRadius = TankConfig.HitRadius
	local width = Terrain.Width()
	local floor = -TankConfig.KillFloorMargin

	local x, y = Ballistics.Muzzle(originX, originY, angle)
	local samples = { { x, y } }
	local steps = 0
	local maxSteps = math.floor(ArenaConfig.MaxFlightSeconds / dt)
	local kind: "Terrain" | "Tank" | "Out" = "Out"
	local hitId: number? = nil

	while steps < maxSteps do
		steps += 1
		vx += ax * dt
		vy += ay * dt
		x += vx * dt
		y += vy * dt

		if x < 0 or x > width or y < floor then
			kind = "Out"
			break
		end

		local armed = steps * dt >= ArenaConfig.ShooterGraceSeconds
		local struck = false
		for _, target in targets do
			if target.id ~= shooterId or armed then
				local dx = x - target.x
				local dy = y - target.y
				if dx * dx + dy * dy <= hitRadius * hitRadius then
					kind = "Tank"
					hitId = target.id
					struck = true
					break
				end
			end
		end
		if struck then
			break
		end

		if y <= Terrain.HeightAt(heights, x) then
			kind = "Terrain"
			break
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
		flightSeconds = steps * dt,
		kind = kind,
		hitId = hitId,
	}
end

return Ballistics
