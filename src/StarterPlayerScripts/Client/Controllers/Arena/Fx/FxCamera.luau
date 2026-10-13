--!strict
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local FxArena = require("./FxArena")
local FxQuality = require("./FxQuality")
local SceneryContext = require("./SceneryContext")

local CAMERA = SceneryConfig.Fx.Camera
local SHAKE_BIND = "ArenaFxShake"
local WHITE = Color3.new(1, 1, 1)
local SCALE_MIN = 0.4
local SCALE_MAX = 3
local FLASH_TWEEN = TweenInfo.new(CAMERA.ScreenFlashSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local FxCamera = {}

local shake = { amplitude = 0, startedAt = 0 }
local punch = { amount = 0, startedAt = 0 }
local framing: { at: Vector2, width: number, untilTime: number }? = nil
local bound = false
local flashFrame: Frame? = nil

local function shakeLeft(now: number): number
	return math.max(0, 1 - (now - shake.startedAt) / CAMERA.ShakeSeconds)
end

local function punchLeft(now: number): number
	return math.max(0, 1 - (now - punch.startedAt) / CAMERA.PunchSeconds)
end

local function unbind()
	if bound then
		RunService:UnbindFromRenderStep(SHAKE_BIND)
		bound = false
	end
	shake.amplitude = 0
	punch.amount = 0
end

local function step()
	local camera = Workspace.CurrentCamera
	local now = os.clock()
	local shaking, punching = shakeLeft(now), punchLeft(now)
	if not camera or (shaking <= 0 and punching <= 0) then
		unbind()
		return
	end
	local phase = (now - shake.startedAt) * CAMERA.ShakeFrequency
	local amount = shake.amplitude * shaking ^ 2
	-- Amplitudes are authored in studs at the arena's usual camera distance under the ArtFov lens; a zoomed-out view
	-- shakes as much on screen as a close one, and a wider lens (a nearer camera) shakes as much as the art one.
	local lens = SceneryContext.DepthScale(camera.FieldOfView)
	local depth = math.abs(camera.CFrame.Position.Z - FxArena.origin.Z) / lens
	local scale = math.clamp(depth / CAMERA.ShakeDistance, SCALE_MIN, SCALE_MAX) * lens
	local offset = Vector3.new(
		math.noise(phase, 1.7) * 2 * amount * scale,
		math.noise(phase, 8.3) * 2 * amount * scale,
		-punch.amount * punching ^ 3 * scale
	)
	local roll = math.rad(math.noise(phase, 4.1) * 2 * amount * CAMERA.ShakeRoll)
	camera.CFrame = camera.CFrame * CFrame.new(offset) * CFrame.Angles(0, 0, roll)
end

local function bind()
	if not bound then
		bound = true
		RunService:BindToRenderStep(SHAKE_BIND, Enum.RenderPriority.Last.Value, step)
	end
end

function FxCamera.Shake(amplitude: number)
	if not FxQuality.EffectsOn() then
		return
	end
	local now = os.clock()
	local remaining = if bound then shake.amplitude * shakeLeft(now) else 0
	local strength = math.min(amplitude, CAMERA.ShakeMax)
	shake.amplitude = math.max(strength, remaining)
	shake.startedAt = now
	FxCamera.Punch(strength * CAMERA.ShakePunch)
	bind()
end

function FxCamera.Punch(amount: number)
	if not FxQuality.EffectsOn() then
		return
	end
	local now = os.clock()
	local remaining = if bound then punch.amount * punchLeft(now) else 0
	punch.amount = math.max(amount, remaining)
	punch.startedAt = now
	bind()
end

function FxCamera.Flash()
	local frame = flashFrame
	if not frame or not FxQuality.EffectsOn() then
		return
	end
	frame.BackgroundTransparency = CAMERA.ScreenFlashTransparency
	TweenService:Create(frame, FLASH_TWEEN, { BackgroundTransparency = 1 }):Play()
end

-- A weapon's camera move: the arena camera holds on `at` (world space) at `width` studs wide for `seconds` of shot
-- time, then goes back to following the shot. The player's own zoom is left as it was.
function FxCamera.Frame(at: Vector3, width: number, seconds: number)
	local arena = at - FxArena.origin
	framing = { at = Vector2.new(arena.X, arena.Y), width = width, untilTime = os.clock() + FxArena.Real(seconds) }
end

function FxCamera.Framing(): (Vector2?, number?)
	local current = framing
	if not current or os.clock() >= current.untilTime then
		framing = nil
		return nil, nil
	end
	return current.at, current.width
end

function FxCamera.BuildFlash(playerGui: Instance): ScreenGui
	local screen = Instance.new("ScreenGui")
	screen.Name = "ArenaFxFlash"
	screen.IgnoreGuiInset = true
	screen.ResetOnSpawn = false

	local frame = Instance.new("Frame")
	frame.Name = "Flash"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = WHITE
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Active = false
	frame.Parent = screen
	screen.Parent = playerGui
	flashFrame = frame
	return screen
end

function FxCamera.Stop()
	unbind()
	framing = nil
	flashFrame = nil
end

return FxCamera
