--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local FxArena = require(script.Parent:WaitForChild("FxArena"))
local FxBits = require(script.Parent:WaitForChild("FxBits"))
local FxBlasts = require(script.Parent:WaitForChild("FxBlasts"))
local FxBursts = require(script.Parent:WaitForChild("FxBursts"))
local FxCamera = require(script.Parent:WaitForChild("FxCamera"))
local FxLabels = require(script.Parent:WaitForChild("FxLabels"))

local FX = SceneryConfig.Fx
local MUZZLE = FX.Muzzle
local WHITE = Color3.new(1, 1, 1)
local FLASH_COLOR = Color3.fromRGB(255, 240, 200)
local BASE_SHELL_SIZE = 1.3

local FxMuzzle = {}

local function aimOf(samples: { { number } }, angle: any, position: Vector3): Vector3
	if type(angle) == "number" then
		return Vector3.new(math.cos(math.rad(angle)), math.sin(math.rad(angle)), 0)
	end
	return (FxArena.SamplePosition(samples, 2) - position).Unit
end

local function sparks(position: Vector3, direction: Vector3, style: FxArena.Style)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(MUZZLE.Sparks) do
		local spread = Vector3.new(rng:NextNumber(-0.5, 0.5), rng:NextNumber(-0.5, 0.5), rng:NextNumber(-0.3, 0.3))
		FxBits.Spawn({
			position = position,
			velocity = (direction + spread).Unit * rng:NextNumber(14, 34),
			size = Vector3.one * 0.35,
			color = style.color,
			life = rng:NextNumber(0.25, 0.5),
			gravity = 40,
			neon = true,
			grounded = false,
		})
	end
end

local function barrelSmoke(position: Vector3, direction: Vector3, style: FxArena.Style)
	FxBursts.Emit(position, MUZZLE.Smoke, {
		color = ColorSequence.new(style.smoke),
		size = FxArena.Fade(1.2 * style.size, 4.5 * style.size),
		transparency = FxArena.Fade(0.35, 1),
		lifetime = NumberRange.new(0.7, 1.5),
		speed = NumberRange.new(4, 12),
		spread = Vector2.new(28, 28),
		acceleration = Vector3.new(FxArena.wind * 0.4, 3, 0),
		drag = 2,
		rotation = NumberRange.new(0, 360),
		rotSpeed = NumberRange.new(-40, 40),
	}, direction)
end

local function recoilDust(userId: number, direction: Vector3)
	local spot = FxArena.tankSpots[userId]
	if not spot then
		return
	end
	local back = Vector3.new(if direction.X >= 0 then -1 else 1, 0.25, 0)
	FxBursts.Emit(FxArena.World(spot.x, spot.y + 0.3, 0), MUZZLE.RecoilDust, {
		color = ColorSequence.new(FX.Debris.Colors[1]:Lerp(WHITE, 0.35)),
		size = FxArena.Fade(1, 3.5),
		transparency = FxArena.Fade(0.4, 1),
		lifetime = NumberRange.new(0.5, 1),
		speed = NumberRange.new(6, 14),
		spread = Vector2.new(20, 60),
		drag = 3,
	}, back)
end

-- `at` is the drawn barrel's tip when known; otherwise the flash sits where the shell's path starts.
function FxMuzzle.Fire(userId: number, samples: { { number } }, angle: any, style: FxArena.Style, at: Vector3?)
	local position = at or FxArena.SamplePosition(samples, 1)
	local direction = aimOf(samples, angle, position)
	local flash = FxBlasts.GlowBall(position, 0.6, FLASH_COLOR:Lerp(style.color, 0.3), MUZZLE.FlashSeconds + 0.1)
	if not flash then
		return
	end
	local flashSize = Vector3.one * MUZZLE.FlashSize * style.size / BASE_SHELL_SIZE
	FxArena.Tween(flash, MUZZLE.FlashSeconds, { Size = flashSize, Transparency = 1 })
	FxLabels.Ring(position, {
		from = style.size,
		to = style.size * 5,
		color = style.smoke,
		seconds = MUZZLE.PuffRingSeconds,
		thickness = 3,
		delay = 0,
	})
	sparks(position, direction, style)
	barrelSmoke(position, direction, style)
	recoilDust(userId, direction)
	FxCamera.Shake(MUZZLE.Kick)
end

return FxMuzzle
