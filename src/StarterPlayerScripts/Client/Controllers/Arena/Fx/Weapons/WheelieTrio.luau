--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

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
local SPARK_LIFE = 0.7
local FLASH_SECONDS = 0.3
local LEFT_WHEEL = 1
local RIGHT_WHEEL = 2
-- Left and right start together; the same clip restarted that fast would be dropped by the throttle.
local REV_STAGGER = 0.12
local REV_PITCH = { 1, 1.12, 0.9 }

local Kit: FxKitTypes.Kit = {}

local function colorOf(variant: any): Color3?
	return if type(variant) == "number" then WHEEL_COLORS[variant] else nil
end

local function buildWheel(color: Color3): Model
	local wheel = Instance.new("Model")
	wheel.Name = "Wheel"
	local neonDisc = { shape = Enum.PartType.Cylinder, material = Enum.Material.Neon }
	SceneryParts.Part("Tire", TIRE_SIZE, TIRE, FACE_TURN, wheel, { shape = Enum.PartType.Cylinder })
	SceneryParts.Part("Rim", RIM_SIZE, color, FACE_TURN, wheel, neonDisc)
	SceneryParts.Part("Spoke", SPOKE_SIZE, SPOKE, CFrame.new(SPOKE_LIFT), wheel, { material = Enum.Material.Neon })
	wheel.WorldPivot = CFrame.identity
	return wheel
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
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

-- The carrier pops open as the first wheel drops out; each wheel revs as it pulls away (the waiting one when it goes).
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Wheel" or info.resting or type(info.variant) ~= "number" then
		return nil
	end
	local variant = info.variant
	local started = false
	return {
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
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	local fx = data.fx
	local color = if type(fx) == "table" then colorOf(fx.wheel) else nil
	if not x or not y or not radius or not color or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	FxDraw.Spray(center, SPARK_COUNT, { color, color:Lerp(Color3.new(1, 1, 1), 0.5) }, SPARK_SPEED, true, SPARK_LIFE)
	local flash = FxBlasts.GlowBall(center, radius * 0.4, color, FLASH_SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius * 1.2, Transparency = 1 })
	end
end

return Kit
