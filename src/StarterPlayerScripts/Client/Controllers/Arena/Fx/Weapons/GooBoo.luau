--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

local SPECIAL = SceneryConfig.Fx.Special
local DEBRIS = SceneryConfig.Fx.Debris
local SPLAT_SECONDS = WeaponConfig.Visuals.GooSplatSeconds
local LIME = Color3.fromRGB(140, 255, 120)
local GOO = { LIME, LIME:Lerp(Color3.new(1, 1, 1), 0.3), LIME:Lerp(Color3.new(0, 0, 0), 0.3) }
local WHITE = Color3.new(1, 1, 1)
local GOO_SPEED = 26
local WOBBLE_SPEED = 10
local WOBBLE_AMOUNT = 0.08
local FLATTEN_SECONDS = 0.15
local PULSES = 2
local PULSE_AMOUNT = 0.3
local PULSE_PITCH_STEP = 0.2
local SLIME_FADE_SECONDS = 1.5

local Kit: FxKitTypes.Kit = {}

local function blob(): Model
	local model = Instance.new("Model")
	model.Name = "GooBlob"
	local glossy = { material = Enum.Material.Glass, transparency = 0.15 }
	SceneryParts.Blob("Goo", Vector3.new(3.4, 1.3, 3.4), LIME, CFrame.new(0, 0.4, 0), model, glossy)
	SceneryParts.Ball("Shine", 0.5, WHITE, Vector3.new(-0.8, 0.8, 1.2), model, { material = Enum.Material.Neon })
	for _, side in { -1, 1 } do
		local cframe = CFrame.new(side * 1.3, 0.9, 0.6) * CFrame.Angles(0, 0, side * math.rad(-30))
		SceneryParts.Part("Strand", Vector3.new(0.18, 1.4, 0.18), GOO[2], cframe, model, glossy)
	end
	for _, side in { -1, 1 } do
		SceneryParts.Ball("Eye", 0.35, GOO[3], Vector3.new(side * 0.5, 0.6, 1.6), model)
	end
	model.WorldPivot = CFrame.new()
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.resting then
		return { build = blob, spin = 0 }
	end
	return { spin = 0, trailColor = LIME }
end

-- In flight the ghost wobbles; resting, it flattens in and pulses twice before it bursts.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local scale: number? = nil
	local flight = math.max(info.flight, 1e-3)
	local where: Vector3? = nil
	if info.resting then
		local spot = info.samples[1]
		where = FxDraw.At(spot[1], spot[2])
		FxSound.Cue(info.weaponId, "Squelch", where)
	end
	local pulsed = 0
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			if where and pulsed < PULSES and elapsed / flight >= (pulsed + 0.25) / PULSES then
				pulsed += 1
				FxSound.Cue(info.weaponId, "Pulse", where, 1 + PULSE_PITCH_STEP * (pulsed - 1))
			end
			if not body then
				return
			end
			scale = scale or body:GetScale()
			local factor = 1 + math.sin(elapsed * WOBBLE_SPEED) * WOBBLE_AMOUNT
			if info.resting then
				local grow = math.min(1, 0.5 + elapsed / FLATTEN_SECONDS * 0.5)
				factor = grow * (1 + PULSE_AMOUNT * math.max(0, math.sin(elapsed / flight * math.pi * 2 * PULSES)))
			end
			body:ScaleTo((scale :: number) * factor)
		end,
	}
end

local function slime(position: Vector3)
	local folder = FxDraw.Folder()
	if not folder then
		return
	end
	local size = Vector3.new(SPECIAL.GooSplat * 1.6, SPECIAL.GooSplat * 0.4, SPECIAL.GooSplat)
	local puddle = SceneryParts.Blob("Slime", size, GOO[3], CFrame.new(position), folder, {
		material = Enum.Material.Glass,
		transparency = 0.25,
	})
	FxArena.Tween(puddle, SLIME_FADE_SECONDS, { Transparency = 1, Size = size * Vector3.new(1.2, 0.3, 1) })
	task.delay(SLIME_FADE_SECONDS + 0.1, puddle.Destroy, puddle)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local position = FxDraw.At(x, y)
	local splash = FxBlasts.GlowBall(position, SPECIAL.GooSplat * 0.3, LIME, SPLAT_SECONDS + 0.1)
	if splash then
		splash.Material = Enum.Material.Glass
		FxArena.Tween(splash, SPLAT_SECONDS, { Size = Vector3.one * SPECIAL.GooSplat * 2, Transparency = 1 })
	end
	FxDraw.Spray(position, SPECIAL.GooDrops, GOO, GOO_SPEED, false, DEBRIS.Life)
	slime(position)
end

return Kit
