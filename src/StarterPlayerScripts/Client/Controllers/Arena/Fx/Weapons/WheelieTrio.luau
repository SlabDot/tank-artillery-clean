--!strict
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local WHEEL_COLORS = {
	Color3.fromRGB(255, 150, 40),
	Color3.fromRGB(60, 220, 255),
	Color3.fromRGB(176, 96, 255),
}
local TIRE = Color3.fromRGB(46, 46, 56)
local TIRE_SIZE = Vector3.new(0.9, 2.2, 2.2)
local RIM_SIZE = Vector3.new(1, 1.3, 1.3)
local SPOKE = Color3.fromRGB(255, 255, 255)
local SPOKE_SIZE = Vector3.new(0.2, 1.9, 0.15)
local SPOKE_LIFT = Vector3.new(0, 0, 0.55)
-- A cylinder's axis is its X; turned a quarter about Y the wheel faces the camera.
local FACE_TURN = CFrame.Angles(0, math.pi / 2, 0)
-- Rolling body radius for each stud of the weapon's shell size.
local ROLL_RADIUS = 1.1
local SPARK_COUNT = 12
local SPARK_SPEED = 30
local SPARK_LIFE = 0.25
local FLASH_SECONDS = 0.25
local LEFT_WHEEL = 1
local RIGHT_WHEEL = 2
-- Left and right start together; the same clip restarted that fast would be dropped by the throttle.
local REV_STAGGER = 0.12
local REV_PITCH = { 1, 1.12, 0.9 }
local WHITE = Color3.new(1, 1, 1)
local DUST = { Color3.fromRGB(150, 120, 90), Color3.fromRGB(190, 165, 130) }
local LATE_WHEEL = 3
-- Resting shells are drawn larger than rolling ones; this keeps the waiting wheel the size it drives at.
local WAITING_SCALE = 0.63
-- The waiting wheel does a burnout, spinning in place and spitting dirt behind it before it peels out.
local BURNOUT_SPIN = 28
local BURNOUT_EVERY = 0.05
local BURNOUT_SPEED = 18
local BURNOUT_SHAKE = 0.25
-- Driving wheels wobble on their axles, hop over little bumps and twinkle as they go.
local WOBBLE_SPEED = 13
local WOBBLE_ANGLE = math.rad(22)
local HOP_SPEED = 9
local HOP_HEIGHT = 0.6
local TWINKLE_EVERY = 0.12
local TWINKLE_SIZE = 0.45
local TWINKLE_SECONDS = 0.25
local DUST_EVERY = 0.08
-- After each blast its hubcap pops off and bounces away, spinning.
local HUBCAP_SIZE = Vector3.new(0.25, 1.4, 1.4)
local HUBCAP_SECONDS = 0.9
local HUBCAP_REACH = 7
local HUBCAP_RISE = 6
local HUBCAP_SPIN = 4
local HUBCAP_FADE = 0.25

local Kit: FxKitTypes.Kit = {}

local function colorOf(variant: any): Color3?
	return if type(variant) == "number" then WHEEL_COLORS[variant] else nil
end

local function buildWheel(color: Color3): Model
	local wheel = Instance.new("Model")
	wheel.Name = "Wheel"
	local disc = { shape = Enum.PartType.Cylinder, material = Enum.Material.SmoothPlastic }
	SceneryParts.Part("Tire", TIRE_SIZE, TIRE, FACE_TURN, wheel, { shape = Enum.PartType.Cylinder })
	SceneryParts.Part("Rim", RIM_SIZE, color, FACE_TURN, wheel, disc)
	SceneryParts.Part("Spoke", SPOKE_SIZE, SPOKE, CFrame.new(SPOKE_LIFT), wheel, { material = Enum.Material.SmoothPlastic })
	wheel.WorldPivot = ArenaScale.OutFrame(CFrame.identity)
	return wheel
end

local function directionOf(info: FxKitTypes.ShellInfo): number
	local spot = FxArena.tankSpots[info.userId]
	local x = info.samples[1][1]
	return if spot and x < spot.x then -1 else 1
end

local function waiting(info: FxKitTypes.ShellInfo): boolean
	return info.kind == "Wheel" and info.resting and info.variant == nil
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if waiting(info) then
		local late = WHEEL_COLORS[LATE_WHEEL]
		return {
			build = function(): Model
				return buildWheel(late)
			end,
			spin = -directionOf(info) * BURNOUT_SPIN,
			scale = WAITING_SCALE,
		}
	end
	local color = colorOf(info.variant)
	if info.kind ~= "Wheel" or not color then
		return nil
	end
	local first, last = info.samples[1], info.samples[#info.samples]
	local speed = if info.flight > 0 then (last[1] - first[1]) / info.flight else 0
	return {
		build = function(): Model
			return buildWheel(color)
		end,
		spin = -speed / (info.style.size * ROLL_RADIUS),
		trailColor = color,
	}
end

local function burnout(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local dir = directionOf(info)
	local nextAt = 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if body then
				local shake = Vector3.new(0, math.abs(math.sin(elapsed * 60)) * BURNOUT_SHAKE, 0)
				body:PivotTo(body:GetPivot() + ArenaScale.Vector(shake))
			end
			if elapsed < nextAt then
				return
			end
			nextAt = elapsed + BURNOUT_EVERY
			local rng = FxArena.rng
			FxBits.Spawn({
				position = position,
				velocity = Vector3.new(-dir * BURNOUT_SPEED * rng:NextNumber(0.6, 1), rng:NextNumber(4, 10), 0),
				size = Vector3.one * rng:NextNumber(0.35, 0.7),
				color = FxArena.Pick(DUST),
				life = 0.7,
				gravity = 50,
				neon = false,
				grounded = true,
			})
		end,
		Finish = function(position: Vector3)
			FxKitArt.Puff(position, 5, DUST[2], 0.7)
		end,
	}
end

local function driving(color: Color3): FxKitTypes.Rider
	local nextTwinkle = 0
	local nextDust = 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if body then
				local pivot = body:GetPivot()
				local hop = math.abs(math.sin(elapsed * HOP_SPEED)) * HOP_HEIGHT
				local wobble = CFrame.Angles(0, math.sin(elapsed * WOBBLE_SPEED) * WOBBLE_ANGLE, 0)
				local lifted = pivot.Position + ArenaScale.Vector(Vector3.new(0, hop, 0))
				body:PivotTo(CFrame.new(lifted) * wobble * pivot.Rotation)
			end
			if elapsed >= nextTwinkle then
				nextTwinkle = elapsed + TWINKLE_EVERY
				local rng = FxArena.rng
				local at = position + Vector3.new(rng:NextNumber(-1.2, 1.2), rng:NextNumber(0.5, 1.8), FxDraw.FrontZ)
				FxKitArt.Stars(at, 1, { WHITE, color:Lerp(WHITE, 0.5) }, TWINKLE_SIZE, 1, TWINKLE_SECONDS)
			end
			if elapsed >= nextDust then
				nextDust = elapsed + DUST_EVERY
				FxDraw.Spray(position, 1, DUST, 6, false, 0.5)
			end
		end,
	}
end

-- The carrier pops open as the first wheel drops out; each wheel revs as it pulls away (the waiting one when it goes).
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if waiting(info) then
		return burnout(info)
	end
	local color = colorOf(info.variant)
	if info.kind ~= "Wheel" or info.resting or not color then
		return nil
	end
	local variant = info.variant :: number
	local started = false
	return FxKitArt.Combine(driving(color), {
		Step = function(_elapsed: number, position: Vector3)
			if started then
				return
			end
			started = true
			if variant == LEFT_WHEEL then
				FxSound.Cue(info.weaponId, "Open", position)
			end
			local delay = if variant == RIGHT_WHEEL then REV_STAGGER else 0
			FxDraw.Later(delay, function()
				FxSound.Cue(info.weaponId, "Rev", position, REV_PITCH[variant])
			end)
		end,
	})
end

local function hubcap(center: Vector3, color: Color3)
	local folder = FxDraw.Folder()
	if not folder then
		return
	end
	local model = Instance.new("Model")
	model.Name = "Hubcap"
	local cap = SceneryParts.Part("Hubcap", HUBCAP_SIZE, color:Lerp(WHITE, 0.35), FACE_TURN, model, {
		shape = Enum.PartType.Cylinder,
	})
	model.PrimaryPart = cap
	model.Parent = folder
	local dir = if FxArena.rng:NextNumber() < 0.5 then -1 else 1
	local start = center + Vector3.new(0, 0, FxDraw.FrontZ)
	FxSound.Cue("WheelieTrio", "Hubcap", center, FxArena.rng:NextNumber(0.95, 1.1))
	FxKitArt.Fly(model, HUBCAP_SECONDS, function(t: number): CFrame
		local bounce = math.abs(math.sin(t * math.pi * 2)) * (1 - t * 0.5)
		local offset = Vector3.new(dir * HUBCAP_REACH * t, HUBCAP_RISE * bounce, 0)
		return CFrame.new(start + offset) * CFrame.Angles(0, 0, -dir * HUBCAP_SPIN * math.pi * t) * FACE_TURN
	end)
	FxArena.Tween(cap, HUBCAP_FADE, { Transparency = 1 }, nil, nil, FxArena.Real(HUBCAP_SECONDS) - HUBCAP_FADE)
	task.delay(FxArena.Real(HUBCAP_SECONDS) + 0.1, model.Destroy, model)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	local fx = data.fx
	local color = if type(fx) == "table" then colorOf(fx.wheel) else nil
	if not x or not y or not radius or not color or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	FxDraw.Spray(center, SPARK_COUNT, { color, color:Lerp(WHITE, 0.5) }, SPARK_SPEED, true, SPARK_LIFE)
	local flash = FxBlasts.GlowBall(center, radius * 0.4, color, FLASH_SECONDS)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius * 1.2, Transparency = 1 })
	end
	hubcap(center, color)
end

return Kit
