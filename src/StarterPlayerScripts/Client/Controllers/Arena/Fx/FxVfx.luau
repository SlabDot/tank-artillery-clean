--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ArenaScale = require("./ArenaScale")
local FxArena = require("./FxArena")
local FxQuality = require("./FxQuality")

local ASSETS = "Assets"
local IMPACTS = "ImpactFx"
local EXPLOSIONS = "ExplosionFx"
local SHELLS = "ShellFx"
-- Effects a weapon's kit plays itself, at a moment of its own (an eruption, a held laser, a burning flare).
local WEAPON_FX = "WeaponFx"
-- The authored effects were built for a blast of this radius in studs; a template's FxRadius overrides it.
local AUTHORED_RADIUS = 40
local RADIUS_ATTRIBUTE = "FxRadius"
local TILT_ATTRIBUTE = "CameraTilt"
local LOOPING_SECONDS = 0.4
local MAX_SECONDS = 6
local KIT_LINGER = 1.5
-- Share of a mesh's life spent fading in; the rest fades it back out.
local PEAK_AT = 0.2
local BEAM_PEAK_AT = 0.1

type Point = { attachment: Attachment, from: Vector3, to: Vector3 }
type Morph = {
	part: BasePart,
	mesh: SpecialMesh?,
	decals: { Decal },
	low: number,
	fromSize: Vector3,
	toSize: Vector3,
	fromScale: Vector3,
	toScale: Vector3,
	fromCFrame: CFrame,
	toCFrame: CFrame,
	spinFrom: number,
	spinTo: number,
	angle: number,
	points: { Point },
	started: number,
	seconds: number,
}
type BeamFade = { beam: Beam, base: NumberSequence, grow: number, started: number, seconds: number }

local FxVfx = {}

local parent: Folder? = nil
local morphs: { Morph } = {}
local beams: { BeamFade } = {}
local stepper: RBXScriptConnection? = nil

local function source(group: string, id: any): Instance?
	if type(id) ~= "string" or not FxQuality.EffectsOn() then
		return nil
	end
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local folder = assets and assets:FindFirstChild(group)
	return folder and folder:FindFirstChild(id)
end

local function number(instance: Instance, name: string): number
	local value = instance:GetAttribute(name)
	return if type(value) == "number" then value else 0
end

-- Emitters follow the authoring plugin's attributes: wait EmitDelay, then either burst EmitCount or stay on
-- for EmitDuration. Emitters authored as already on are looping parts of the effect and run briefly.
local function fire(emitter: ParticleEmitter): number
	local delay = number(emitter, "EmitDelay")
	local duration = number(emitter, "EmitDuration")
	local count = number(emitter, "EmitCount")
	local looping = emitter.Enabled
	emitter.Enabled = false
	local on = if duration > 0 then duration elseif looping then LOOPING_SECONDS else 0
	task.delay(delay, function()
		if not emitter.Parent then
			return
		end
		if on > 0 then
			emitter.Enabled = true
			task.delay(on, function()
				emitter.Enabled = false
			end)
		end
		if count > 0 then
			emitter:Emit(FxArena.Count(count))
		end
	end)
	return delay + on + emitter.Lifetime.Max
end

local function between(low: number, high: number): number
	return low + (high - low) * FxArena.rng:NextNumber()
end

local function range(instance: Instance, name: string): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "NumberRange" then between(value.Min, value.Max) else number(instance, name)
end

local function vector(instance: Instance, name: string): Vector3
	local value = instance:GetAttribute(name)
	return if typeof(value) == "Vector3" then value else Vector3.zero
end

local function pulse(t: number, peak: number): number
	return if t < peak then t / peak else 1 - ((t - peak) / (1 - peak)) ^ 2
end

local function fadeSequence(base: NumberSequence, opacity: number, factor: number?): NumberSequence
	local points = {}
	for _, point in base.Keypoints do
		local value = 1 - (1 - math.min(point.Value * (factor or 1), 1)) * opacity
		table.insert(points, NumberSequenceKeypoint.new(point.Time, value, point.Envelope))
	end
	return NumberSequence.new(points)
end

local function stepMorph(morph: Morph, now: number, dt: number): boolean
	if now < morph.started then
		return true
	end
	local t = math.clamp((now - morph.started) / morph.seconds, 0, 1)
	local eased = 1 - (1 - t) ^ 2
	local part = morph.part
	part.Size = morph.fromSize:Lerp(morph.toSize, eased)
	if morph.mesh then
		morph.mesh.Scale = morph.fromScale:Lerp(morph.toScale, eased)
	end
	morph.angle += (morph.spinFrom + (morph.spinTo - morph.spinFrom) * t) * dt
	part.CFrame = morph.fromCFrame:Lerp(morph.toCFrame, eased) * CFrame.Angles(0, morph.angle, 0)
	local transparency = 1 - (1 - morph.low) * pulse(t, PEAK_AT)
	for _, decal in morph.decals do
		decal.Transparency = transparency
	end
	for _, point in morph.points do
		point.attachment.Position = point.from:Lerp(point.to, eased)
	end
	return t < 1
end

local function step(dt: number)
	local now = os.clock()
	for index = #morphs, 1, -1 do
		local morph = morphs[index]
		if not morph.part.Parent or not stepMorph(morph, now, dt) then
			table.remove(morphs, index)
		end
	end
	for index = #beams, 1, -1 do
		local fade = beams[index]
		local t = (now - fade.started) / fade.seconds
		if not fade.beam.Parent or t >= 1 then
			table.remove(beams, index)
			fade.beam.Enabled = false
		elseif t >= 0 then
			local growing = fade.grow > 1
			local opacity = if growing then math.min(t / BEAM_PEAK_AT, 1) else pulse(t, BEAM_PEAK_AT)
			fade.beam.Transparency = fadeSequence(fade.base, opacity, 1 + (fade.grow - 1) * t)
			fade.beam.Enabled = true
		end
	end
	local active = stepper
	if #morphs == 0 and #beams == 0 and active then
		active:Disconnect()
		stepper = nil
	end
end

local function run()
	if not stepper and (#morphs > 0 or #beams > 0) then
		stepper = RunService.Heartbeat:Connect(step)
	end
end

local function decalsOf(part: BasePart): { Decal }
	local list = {}
	for _, child in part:GetChildren() do
		if child:IsA("Decal") then
			table.insert(list, child)
		end
	end
	return list
end

local function lowestTransparency(decals: { Decal }): number
	local low = 1
	for _, decal in decals do
		low = math.min(low, number(decal, "Transparency_Start"), number(decal, "Transparency_End"))
	end
	return low
end

local function startMorph(model: Model, start: BasePart, finish: BasePart, delay: number, seconds: number)
	local low, high = vector(model, "MinInitRot"), vector(model, "MaxInitRot")
	local turn = CFrame.Angles(
		math.rad(between(low.X, high.X)),
		math.rad(between(low.Y, high.Y)),
		math.rad(between(low.Z, high.Z))
	)
	local fromCFrame = start.CFrame * turn
	local mesh = start:FindFirstChildOfClass("SpecialMesh")
	local endMesh = finish:FindFirstChildOfClass("SpecialMesh")
	local points: { Point } = {}
	for _, child in start:GetChildren() do
		local twin = if child:IsA("Attachment") then finish:FindFirstChild(child.Name) else nil
		if child:IsA("Attachment") and twin and twin:IsA("Attachment") then
			table.insert(points, { attachment = child, from = child.Position, to = twin.Position })
		end
	end
	local decals = decalsOf(start)
	for _, decal in decals do
		decal.Transparency = 1
	end
	table.insert(morphs, {
		part = start,
		mesh = mesh,
		decals = decals,
		low = lowestTransparency(decals),
		fromSize = start.Size,
		toSize = finish.Size,
		fromScale = if mesh then mesh.Scale else Vector3.one,
		toScale = if endMesh then endMesh.Scale elseif mesh then mesh.Scale else Vector3.one,
		fromCFrame = fromCFrame,
		toCFrame = fromCFrame.Rotation + finish.Position,
		spinFrom = range(model, "Part_RotSpeed_Start"),
		spinTo = range(model, "Part_RotSpeed_End"),
		angle = 0,
		points = points,
		started = os.clock() + delay,
		seconds = math.max(seconds, 0.05),
	})
end

-- Mesh emitters from the authoring plugin are a Model with a `Start` and an `End` part: each copy grows from
-- the Start part's size, mesh, attachments and spin to the End part's over EffectDuration while fading in
-- and out. The End part is only the target.
local function playMorph(model: Model): number
	local start, finish = model:FindFirstChild("Start"), model:FindFirstChild("End")
	if not start or not finish or not start:IsA("BasePart") or not finish:IsA("BasePart") then
		return 0
	end
	finish.Transparency = 1
	for _, decal in decalsOf(finish) do
		decal.Transparency = 1
	end
	local delay = number(model, "EmitDelay")
	local seconds = range(model, "EffectDuration")
	local copies = math.max(1, math.floor(number(model, "EmitCount")))
	startMorph(model, start, finish, delay, seconds)
	for _ = 2, copies do
		local copy = start:Clone()
		copy.Parent = model
		startMorph(model, copy, finish, delay, seconds)
	end
	return delay + seconds
end

local function playBeam(beam: Beam): number
	local seconds = range(beam, "EffectDuration")
	if seconds <= 0 then
		return 0
	end
	local delay = number(beam, "EmitDelay")
	-- The plugin saves a beam's transparency already multiplied by Transparency_Scale_End, then fades it by
	-- scaling from 1 up to that over its life.
	local grow = math.max(number(beam, "Transparency_Scale_End"), 1)
	local base = fadeSequence(beam.Transparency, 1, 1 / grow)
	beam.Enabled = false
	table.insert(beams, { beam = beam, base = base, grow = grow, started = os.clock() + delay, seconds = seconds })
	return delay + seconds
end

local function play(template: Instance, position: Vector3, radius: number, turn: CFrame?)
	local container = parent
	if not container then
		return
	end
	local effect = template:Clone() :: Model
	local authored = template:GetAttribute(RADIUS_ATTRIBUTE)
	effect:ScaleTo(radius / (if type(authored) == "number" then authored else AUTHORED_RADIUS))
	ArenaScale.Fit(effect)
	effect:PivotTo(ArenaScale.OutFrame(CFrame.new(position) * (turn or CFrame.identity)))
	if turn then
		-- Emitter acceleration is in world space, so it has to be turned with the effect by hand.
		for _, emitter in effect:GetDescendants() do
			if emitter:IsA("ParticleEmitter") then
				emitter.Acceleration = turn:VectorToWorldSpace(emitter.Acceleration)
			end
		end
	end
	effect.Parent = container
	local seconds = 0
	for _, model in effect:GetDescendants() do
		if model:IsA("Model") then
			seconds = math.max(seconds, playMorph(model))
		end
	end
	for _, item in effect:GetDescendants() do
		if item:IsA("ParticleEmitter") then
			seconds = math.max(seconds, fire(item))
		elseif item:IsA("Beam") then
			seconds = math.max(seconds, playBeam(item))
		end
	end
	run()
	task.delay(math.min(seconds, MAX_SECONDS), effect.Destroy, effect)
end

local function playLater(template: Instance, position: Vector3, radius: number, delay: number, turn: CFrame?)
	if delay > 0 then
		task.delay(delay, play, template, position, radius, turn)
	else
		play(template, position, radius, turn)
	end
end

local function variants(weaponId: any): { Instance }
	local folder = source(IMPACTS, weaponId)
	return if folder then folder:GetChildren() else {}
end

function FxVfx.Reset(folder: Folder?)
	parent = folder
	table.clear(morphs)
	table.clear(beams)
end

function FxVfx.HasImpact(weaponId: any): boolean
	return #variants(weaponId) > 0
end

-- Plays the weapon's own impact; weapons with several variants (flavours, colours) pick one each blast.
-- A cone's impact is aimed from the barrel by FxFlame instead, and a fizzled shot (radius 0) shows none.
function FxVfx.Impact(weaponId: any, position: Vector3, radius: number, delay: number)
	local weapon = if type(weaponId) == "string" then WeaponConfig.Weapons[weaponId] else nil
	if radius <= 0 or (weapon and weapon.behavior == "Cone") then
		return
	end
	local list = variants(weaponId)
	if #list > 0 then
		playLater(FxArena.Pick(list), position, radius, delay)
	end
end

-- Plays the weapon's impact turned to `angle` degrees; `facing` is the direction the template was authored in.
function FxVfx.Aimed(weaponId: any, position: Vector3, radius: number, angle: number, facing: number, delay: number)
	local list = variants(weaponId)
	if #list > 0 and radius > 0 then
		playLater(FxArena.Pick(list), position, radius, delay, CFrame.Angles(0, 0, math.rad(angle - facing)))
	end
end

-- Returns false when the explosion style has no authored effect, so the caller draws its own fireball.
function FxVfx.Explosion(explosionId: string, position: Vector3, radius: number, delay: number): boolean
	local template = source(EXPLOSIONS, explosionId)
	if not template or not template:IsA("Model") then
		return false
	end
	local tilt = template:GetAttribute(TILT_ATTRIBUTE)
	local degrees = if type(tilt) == "number" then tilt else ExplosionConfig.CameraTilt
	playLater(template, position, radius, delay, CFrame.Angles(math.rad(degrees), 0, 0))
	return true
end

-- Plays a WeaponFx effect once, like an impact.
function FxVfx.Effect(name: string, position: Vector3, radius: number, delay: number)
	local template = source(WEAPON_FX, name)
	if template and template:IsA("Model") and radius > 0 then
		playLater(template, position, radius, delay)
	end
end

-- Starts a WeaponFx effect that stays on until released: emitters with a rate keep running, the rest burst once,
-- beams show. The caller places and moves its parts (it comes drawn: ArenaScale); nil when effects are off or it is
-- missing.
function FxVfx.Hold(name: string, at: CFrame): Model?
	local template = source(WEAPON_FX, name)
	local container = parent
	if not template or not template:IsA("Model") or not container then
		return nil
	end
	local effect = template:Clone()
	ArenaScale.Fit(effect)
	effect:PivotTo(ArenaScale.OutFrame(at))
	effect.Parent = container
	for _, item in effect:GetDescendants() do
		if item:IsA("ParticleEmitter") then
			item.Enabled = item.Rate > 0
			local count = number(item, "EmitCount")
			if count > 0 then
				item:Emit(FxArena.Count(count))
			end
		elseif item:IsA("Beam") then
			item.Enabled = true
		end
	end
	return effect
end

-- Stops a held effect and removes it once its last particles have faded.
function FxVfx.Release(effect: Model)
	local lasts = 0
	for _, item in effect:GetDescendants() do
		if item:IsA("ParticleEmitter") then
			item.Enabled = false
			lasts = math.max(lasts, item.Lifetime.Max)
		elseif item:IsA("Beam") then
			item.Enabled = false
		end
	end
	task.delay(math.min(lasts, MAX_SECONDS), effect.Destroy, effect)
end

-- The weapon's flight trails and sparkles, sized so the authored projectile matches `studs`.
function FxVfx.ShellKit(weaponId: any, studs: number, at: CFrame, container: Instance): Model?
	local template = source(SHELLS, weaponId)
	if not template or not template:IsA("Model") then
		return nil
	end
	local kit = template:Clone()
	local extents = kit:GetExtentsSize()
	kit:ScaleTo(studs / math.max(extents.X, extents.Y, extents.Z, 0.1))
	ArenaScale.Fit(kit)
	-- Placed before parenting, or its trails streak in from where the template was authored.
	kit:PivotTo(ArenaScale.OutFrame(at))
	kit.Parent = container
	return kit
end

function FxVfx.StopKit(kit: Model)
	for _, emitter in kit:GetDescendants() do
		if emitter:IsA("ParticleEmitter") then
			emitter.Enabled = false
		end
	end
	-- Trails keep drawing from wherever the kit stops, so it stays put until they fade.
	task.delay(KIT_LINGER, kit.Destroy, kit)
end

return FxVfx
