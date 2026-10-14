--!strict

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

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
local SWAY_SPEED = 6
local SWAY_ANGLE = math.rad(14)
local DRIP_EVERY = 0.07
local DRIP_SIZE = 0.45
local DRIP_LIFE = 0.9
-- After the burst the little ghost that was inside floats up out of the slime, wobbling, and fades away.
local WISP_SIZE = Vector3.new(2.2, 2.6, 1.4)
local WISP_RISE = 9
local WISP_SWAY = 1.4
local WISP_SECONDS = 1.4
local WISP_DELAY = 0.15

local Kit: FxKitTypes.Kit = {}

local function blob(): Model
	local model = Instance.new("Model")
	model.Name = "GooBlob"
	local glossy = { material = Enum.Material.Glass, transparency = 0.15 }
	SceneryParts.Blob("Goo", Vector3.new(3.4, 1.3, 3.4), LIME, CFrame.new(0, 0.4, 0), model, glossy)
	SceneryParts.Ball("Shine", 0.5, WHITE, Vector3.new(-0.8, 0.8, 1.2), model, { material = Enum.Material.SmoothPlastic })
	for _, side in { -1, 1 } do
		local cframe = CFrame.new(side * 1.3, 0.9, 0.6) * CFrame.Angles(0, 0, side * math.rad(-30))
		SceneryParts.Part("Strand", Vector3.new(0.18, 1.4, 0.18), GOO[2], cframe, model, glossy)
	end
	for _, side in { -1, 1 } do
		SceneryParts.Ball("Eye", 0.35, GOO[3], Vector3.new(side * 0.5, 0.6, 1.6), model)
	end
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.resting then
		return { build = blob, spin = 0 }
	end
	return { spin = 0, trailColor = LIME }
end

local function drip(position: Vector3)
	local rng = FxArena.rng
	FxBits.Spawn({
		position = position + Vector3.new(rng:NextNumber(-0.6, 0.6), -0.8, 0),
		velocity = Vector3.new(rng:NextNumber(-2, 2), rng:NextNumber(-4, 0), 0),
		size = Vector3.one * DRIP_SIZE * rng:NextNumber(0.6, 1.2),
		color = FxArena.Pick(GOO),
		life = DRIP_LIFE,
		gravity = DEBRIS.Gravity * 0.5,
		neon = false,
		grounded = true,
	})
end

-- In flight the ghost sways and drips slime; resting, it flattens in and pulses twice before it bursts.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local dripping = if info.resting then nil else FxKitArt.Every(DRIP_EVERY, drip)
	local scale: number? = nil
	local flight = math.max(info.flight, 1e-3)
	local where: Vector3? = nil
	if info.resting then
		local spot = info.samples[1]
		where = FxDraw.At(spot[1], spot[2])
		FxSound.Cue(info.weaponId, "Squelch", where)
	end
	local pulsed = 0
	return FxKitArt.Combine(dripping, {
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
			if not info.resting then
				body:PivotTo(body:GetPivot() * CFrame.Angles(0, 0, math.sin(elapsed * SWAY_SPEED) * SWAY_ANGLE))
			end
		end,
	})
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

local function wisp(position: Vector3)
	local folder = FxDraw.Folder()
	if not folder then
		return
	end
	local model = Instance.new("Model")
	model.Name = "GooWisp"
	local look = { material = Enum.Material.SmoothPlastic, transparency = 0.35 }
	SceneryParts.Blob("Wisp", WISP_SIZE, LIME:Lerp(WHITE, 0.6), CFrame.new(), model, look)
	SceneryParts.Blob("Tail", WISP_SIZE * 0.55, LIME:Lerp(WHITE, 0.6), CFrame.new(0.5, -1.3, 0), model, look)
	for _, side in { -1, 1 } do
		SceneryParts.Ball("Eye", 0.4, GOO[3], Vector3.new(side * 0.45, 0.35, WISP_SIZE.Z / 2), model)
	end
	SceneryParts.Ball("Mouth", 0.5, GOO[3], Vector3.new(0, -0.3, WISP_SIZE.Z / 2), model)
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	model.Parent = folder
	FxSound.Cue("GooBoo", "Boo", position)
	FxKitArt.FadeModel(model, WISP_SECONDS)
	FxKitArt.Fly(model, WISP_SECONDS, function(t: number): CFrame
		local sway = math.sin(t * math.pi * 3) * WISP_SWAY
		return CFrame.new(position + Vector3.new(sway, WISP_RISE * (1 - (1 - t) ^ 2), 0))
			* CFrame.Angles(0, 0, -sway * 0.15)
	end)
	task.delay(FxArena.Real(WISP_SECONDS) + 0.1, model.Destroy, model)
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
	FxDraw.Later(WISP_DELAY, function()
		wisp(position)
	end)
end

return Kit
