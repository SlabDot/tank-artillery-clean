--!strict
local RunService = game:GetService("RunService")

local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")

local FROSTING = Color3.fromRGB(255, 140, 200)
local DOUGH = Color3.fromRGB(214, 150, 80)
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
local STREAK_SECONDS = 0.25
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
local LAND_SQUASH_SECONDS = 0.35
local LAND_SQUASH = 0.25
local BUMP_HEIGHT = 0.25
local HOLE_SIZE = 0.22
local HOLE_HOPS = { { reach = 0.8, height = 0.7, seconds = 0.45 }, { reach = 0.45, height = 0.25, seconds = 0.28 } }
local HOLE_ROLL = 0.6
local HOLE_ROLL_SECONDS = 0.6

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

-- Turns like a wheel by the distance it covers and bumps along on its rim; it lands with a doughy squash, and the
-- sprinkle streaks behind it lengthen, and its rumble rises, with its speed.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Roll" then
		return nil
	end
	local radius = info.style.size * ROLL_RADIUS
	local lastX: number? = nil
	local turned, lastElapsed, nextStreak, nextRumble = 0, 0, 0, 0
	local landed = false
	local scale: number? = nil
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			local moved = position.X - (lastX or position.X)
			local dt = elapsed - lastElapsed
			turned += moved
			lastX, lastElapsed = position.X, elapsed
			if body then
				local bump = math.abs(math.sin(turned / radius * 2)) * BUMP_HEIGHT
				local rolled = CFrame.new(position + Vector3.new(0, bump, 0)) * CFrame.Angles(0, 0, -turned / radius)
				body:PivotTo(ArenaScale.OutFrame(rolled))
				if elapsed <= LAND_SQUASH_SECONDS then
					scale = scale or body:GetScale()
					local t = elapsed / LAND_SQUASH_SECONDS
					body:ScaleTo((scale :: number) * (1 - LAND_SQUASH * math.sin(t * math.pi * 2) * (1 - t)))
				end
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

local function animate(seconds: number, step: (t: number) -> boolean)
	local start = os.clock()
	local real = math.max(FxArena.Real(seconds), 1e-3)
	local connection: RBXScriptConnection? = nil
	connection = RunService.Heartbeat:Connect(function()
		local t = math.min((os.clock() - start) / real, 1)
		if not step(t) or t >= 1 then
			(connection :: RBXScriptConnection):Disconnect()
		end
	end)
end

local function groundY(worldX: number): number
	return FxArena.origin.Y + Terrain.HeightAt(FxArena.heights, worldX - FxArena.origin.X)
end

-- Arcs (or, with no height, rolls along the ground) from `from` to `toX`, turning like a ball, then calls `done`.
local function travel(part: BasePart, from: Vector3, toX: number, height: number, seconds: number, done: () -> ())
	local lift = ArenaScale.Unstuds(part.Size.Y) / 2
	local landY = groundY(toX) + lift
	animate(seconds, function(t: number): boolean
		if not part.Parent then
			return false
		end
		local x = from.X + (toX - from.X) * t
		local y = if height > 0
			then from.Y + (landY - from.Y) * t + height * 4 * t * (1 - t)
			else groundY(x) + lift
		part.CFrame = ArenaScale.OutFrame(CFrame.new(x, y, from.Z) * CFrame.Angles(0, 0, (from.X - x) / lift))
		if t >= 1 then
			done()
		end
		return true
	end)
end

-- The after-beat: the donut hole pops free, bounces twice and rolls off on its own.
local function holeEscapes(center: Vector3, radius: number, direction: number)
	local size = math.max(radius * HOLE_SIZE, 0.8)
	local seconds = FxArena.Real(HOLE_HOPS[1].seconds + HOLE_HOPS[2].seconds + HOLE_ROLL_SECONDS) + 0.6
	local look = { shape = Enum.PartType.Ball }
	local hole = FxKitArt.Piece("DonutHole", Vector3.one * size, DOUGH, CFrame.new(center), seconds, look)
	if not hole then
		return
	end
	local function step(index: number, from: Vector3)
		local leg = HOLE_HOPS[index]
		if not leg then
			local toX = from.X + direction * radius * HOLE_ROLL
			travel(hole, from, toX, 0, HOLE_ROLL_SECONDS, function()
				FxArena.Tween(hole, 0.3, { Transparency = 1 })
			end)
			return
		end
		travel(hole, from, from.X + direction * radius * leg.reach, radius * leg.height, leg.seconds, function()
			local landed = ArenaScale.In(hole.Position)
			FxSound.Cue("DonutDash", "Hop", landed, 1 + (index - 1) * 0.15)
			step(index + 1, landed)
		end)
	end
	step(1, center)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	FxDraw.Ring(x, y, radius * 0.3, radius, RING_SECONDS, FROSTING)
	local center = FxDraw.At(x, y)
	FxDraw.Spray(center, CRUMB_COUNT, CRUMBS, CRUMB_SPEED, false, CRUMB_LIFE)
	FxDraw.Spray(center, SPRINKLE_COUNT, SPRINKLES, SPRINKLE_SPEED, false, SPRINKLE_LIFE)
	local shooter = FxArena.tankSpots[data.userId]
	local direction = if shooter and shooter.x > x then -1 else 1
	holeEscapes(center + Vector3.new(0, radius * 0.2, 0.5), radius, direction)
end

return Kit
