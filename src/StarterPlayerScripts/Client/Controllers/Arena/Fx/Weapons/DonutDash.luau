--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

local FROSTING = Color3.fromRGB(255, 140, 200)
local CRUMBS = { Color3.fromRGB(196, 140, 84), Color3.fromRGB(150, 98, 54), Color3.fromRGB(226, 180, 120) }
local SPRINKLES = {
	Color3.fromRGB(255, 80, 80),
	Color3.fromRGB(80, 200, 255),
	Color3.fromRGB(255, 230, 80),
	Color3.fromRGB(120, 230, 120),
	Color3.fromRGB(255, 255, 255),
}
-- Rolling body radius for each stud of the weapon's shell size.
local ROLL_RADIUS = 1.1
local FLIGHT_SPIN = -5
local STREAK_EVERY = 0.05
local STREAK_PER_SPEED = 0.12
local STREAK_MIN = 0.3
local STREAK_MAX = 4
local STREAK_WIDTH = 0.18
local STREAK_SECONDS = 0.3
local STREAK_SPREAD = 0.9
local RING_SECONDS = 0.45
local CRUMB_COUNT = 14
local CRUMB_SPEED = 26
local CRUMB_LIFE = 1.2
local SPRINKLE_COUNT = 12
local SPRINKLE_SPEED = 32
local SPRINKLE_LIFE = 0.8
local RUMBLE_EVERY = 0.55
local RUMBLE_FULL_SPEED = 40
local RUMBLE_PITCH_RISE = 0.5

local Kit: FxKitTypes.Kit = {}

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return { spin = if info.kind == "Roll" then 0 else FLIGHT_SPIN }
end

local function streak(position: Vector3, speed: number, dir: number)
	local length = math.clamp(speed * STREAK_PER_SPEED, STREAK_MIN, STREAK_MAX)
	local offset = Vector3.new(-dir * length / 2, FxArena.rng:NextNumber(-STREAK_SPREAD, STREAK_SPREAD), 0)
	local size = Vector3.new(length, STREAK_WIDTH, STREAK_WIDTH)
	local part = FxDraw.Neon("Sprinkle", size, FxArena.Pick(SPRINKLES), CFrame.new(position + offset), STREAK_SECONDS)
	if part then
		FxArena.Tween(part, STREAK_SECONDS, { Transparency = 1, Size = size * Vector3.new(0.3, 1, 1) })
	end
end

-- Turns like a wheel by the distance it covers; sprinkle streaks behind it lengthen, and its rumble rises, with its speed.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Roll" then
		return nil
	end
	local radius = info.style.size * ROLL_RADIUS
	local lastX: number? = nil
	local turned, lastElapsed, nextStreak, nextRumble = 0, 0, 0, 0
	local landed = false
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			local moved = position.X - (lastX or position.X)
			local dt = elapsed - lastElapsed
			turned += moved
			lastX, lastElapsed = position.X, elapsed
			if body then
				body:PivotTo(CFrame.new(position) * CFrame.Angles(0, 0, -turned / radius))
			end
			if not landed then
				landed = true
				FxSound.Cue(info.weaponId, "Land", position)
			end
			if elapsed >= nextRumble and dt > 0 and math.abs(moved) > 0 then
				nextRumble = elapsed + RUMBLE_EVERY
				local speed = math.clamp(math.abs(moved) / dt / RUMBLE_FULL_SPEED, 0, 1)
				FxSound.Cue(info.weaponId, "Roll", position, 1 + RUMBLE_PITCH_RISE * speed)
			end
			if elapsed >= nextStreak and dt > 0 and math.abs(moved) > 0 then
				nextStreak = elapsed + STREAK_EVERY
				streak(position, math.abs(moved) / dt, math.sign(moved))
			end
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	FxDraw.Ring(x, y, radius * 0.3, radius, RING_SECONDS, FROSTING)
	local center = FxDraw.At(x, y)
	FxDraw.Spray(center, CRUMB_COUNT, CRUMBS, CRUMB_SPEED, false, CRUMB_LIFE)
	FxDraw.Spray(center, SPRINKLE_COUNT, SPRINKLES, SPRINKLE_SPEED, true, SPRINKLE_LIFE)
end

return Kit
