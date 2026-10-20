--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local MasteryConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/MasteryConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ArenaScale = require("./ArenaScale")
local FxArena = require("./FxArena")
local FxGhosts = require("./FxGhosts")
local FxQuality = require("./FxQuality")
local FxVfx = require("./FxVfx")
local FxWeaponKits = require("./FxWeaponKits")
local SceneryParts = require("./SceneryParts")

local FX = SceneryConfig.Fx
local SHELL = FX.Shell
local WHISTLE = FX.Whistle
local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local ASSETS = "Assets"
local WEAPON_MODELS = "WeaponModels"
-- Degrees from the model's +X to its nose, for pointed models that should fly nose-first (docs/WORLD.md).
local NOSE_ATTRIBUTE = "NoseAngle"
local MODEL_SIZE = 2.6
local TUMBLE_SPEED = 2.5
local WHITE = Color3.new(1, 1, 1)
local STEP_SECONDS = ArenaConfig.SimStep * ArenaConfig.SampleEvery
-- Trails stay on screen for a while, so they glow only a little; the bloom washes out anything brighter.
local TRAIL_EMISSION = 0.3
local SPARK_EMISSION = 0.6

type KindLook = { scale: number, trail: boolean, whistle: boolean, emitters: boolean }

local NO_LOOK: FxWeaponKits.Look = {}
local DEFAULT_LOOK: KindLook = { scale = 1, trail = true, whistle = true, emitters = true }
local RESTING_LOOK: KindLook = { scale = 1.35, trail = false, whistle = false, emitters = false }
local SHARD_LOOK: KindLook = { scale = 0.6, trail = true, whistle = false, emitters = false }
local GROUND_LOOK: KindLook = { scale = 0.85, trail = true, whistle = false, emitters = true }
local BURIED_LOOK: KindLook = { scale = 1, trail = false, whistle = false, emitters = true }
local KIND_LOOKS: { [string]: KindLook } = {
	Mine = SHARD_LOOK,
	Pellet = SHARD_LOOK,
	Petal = SHARD_LOOK,
	Quill = SHARD_LOOK,
	Crayon = SHARD_LOOK,
	Roll = GROUND_LOOK,
	Skim = GROUND_LOOK,
	Wheel = GROUND_LOOK,
	Burrow = BURIED_LOOK,
	Bore = BURIED_LOOK,
	Cone = { scale = 2.2, trail = false, whistle = false, emitters = true },
	Bubble = { scale = 1.8, trail = false, whistle = false, emitters = false },
	-- Drops fall several at once; a whistle label on each would bury the strike under text.
	Drop = { scale = 1.15, trail = true, whistle = false, emitters = true },
}

type Shell = {
	tracer: Part,
	body: Model?,
	kit: Model?,
	nose: number?,
	tumble: number,
	mesh: SpecialMesh,
	light: PointLight?,
	whistle: TextLabel?,
	samples: { { number } },
	start: number,
	flight: number,
	style: FxArena.Style,
	userId: number,
	ghost: boolean,
	emitters: { ParticleEmitter },
	rider: FxWeaponKits.Rider?,
	depth: Vector3,
	-- From the path's start to the drawn barrel's tip; fades out over MuzzleBlendSeconds.
	muzzle: Vector3,
}

local FxShells = {}

local log = Log.new("FxShells")
local shells: { Shell } = {}
local parent: Folder? = nil

local function addTrail(tracer: Part, style: FxArena.Style, color: Color3?)
	local top = Instance.new("Attachment")
	top.Name = "TrailTop"
	top.Position = ArenaScale.Vector(Vector3.new(0, style.trailWidth / 2, 0))
	top.Parent = tracer
	local bottom = Instance.new("Attachment")
	bottom.Name = "TrailBottom"
	bottom.Position = ArenaScale.Vector(Vector3.new(0, -style.trailWidth / 2, 0))
	bottom.Parent = tracer
	local trail = Instance.new("Trail")
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = SHELL.TrailLifetime
	trail.LightEmission = TRAIL_EMISSION
	trail.FaceCamera = true
	trail.MinLength = ArenaScale.Studs(0.1)
	local tint = color or style.color
	trail.Color = ColorSequence.new(tint:Lerp(WHITE, 0.4), tint:Lerp(style.smoke, 0.7))
	trail.Transparency = FxArena.Fade(0.05, 1)
	trail.WidthScale = FxArena.Fade(1, 0)
	trail.Parent = tracer
end

-- A mastered weapon's shells leave a wider streak in its star's colours, over whatever trail the weapon has.
local function addStarTrail(tracer: Part, width: number, stars: number)
	local star = MasteryConfig.Stars[math.min(stars, #MasteryConfig.Stars)]
	if not star or #star.trail == 0 then
		return
	end
	local top = Instance.new("Attachment")
	top.Position = ArenaScale.Vector(Vector3.new(0, width * 0.7, 0))
	top.Parent = tracer
	local bottom = Instance.new("Attachment")
	bottom.Position = ArenaScale.Vector(Vector3.new(0, -width * 0.7, 0))
	bottom.Parent = tracer
	local keys = {}
	for index, color in star.trail do
		table.insert(keys, ColorSequenceKeypoint.new(if #star.trail == 1 then 0 else (index - 1) / (#star.trail - 1), color))
	end
	if #keys == 1 then
		table.insert(keys, ColorSequenceKeypoint.new(1, star.trail[1]))
	end
	local trail = Instance.new("Trail")
	trail.Name = "StarTrail"
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = SHELL.TrailLifetime * 1.5
	trail.LightEmission = TRAIL_EMISSION
	trail.FaceCamera = true
	trail.MinLength = ArenaScale.Studs(0.1)
	trail.Color = ColorSequence.new(keys)
	trail.Transparency = FxArena.Fade(0.15, 1)
	trail.WidthScale = FxArena.Fade(1, 0)
	trail.Parent = tracer
end

local function addEmitters(tracer: Part, style: FxArena.Style): { ParticleEmitter }
	if not FxQuality.EffectsOn() then
		return {}
	end
	local rate = FxArena.Count(SHELL.TrailRate)
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "Smoke"
	smoke.Texture = SMOKE_TEXTURE
	smoke.Rate = rate
	smoke.Color = ColorSequence.new(style.smoke)
	smoke.Size = FxArena.Fade(style.size * 0.9, style.size * 2.4)
	smoke.Transparency = FxArena.Fade(0.45, 1)
	smoke.Lifetime = NumberRange.new(0.5, 0.9)
	smoke.Speed = NumberRange.new(0.5, 2)
	smoke.SpreadAngle = Vector2.new(180, 180)
	ArenaScale.Fit(smoke)
	smoke.Parent = tracer

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "Sparks"
	sparks.Texture = SPARK_TEXTURE
	sparks.Rate = rate / 2
	sparks.Color = ColorSequence.new(style.color)
	sparks.LightEmission = SPARK_EMISSION
	sparks.Size = FxArena.Fade(style.size * 0.5, 0)
	sparks.Transparency = FxArena.Fade(0, 1)
	sparks.Lifetime = NumberRange.new(0.3, 0.6)
	sparks.Speed = NumberRange.new(2, 8)
	sparks.SpreadAngle = Vector2.new(180, 180)
	ArenaScale.Fit(sparks)
	sparks.Parent = tracer
	return { smoke, sparks }
end

local function addLight(tracer: Part, style: FxArena.Style): PointLight?
	if FxArena.quality.low then
		return nil
	end
	local light = Instance.new("PointLight")
	light.Color = style.color
	light.Range = ArenaScale.Studs(SHELL.GlowRange)
	light.Brightness = SHELL.GlowBrightness
	light.Parent = tracer
	return light
end

local function addWhistle(tracer: Part, style: FxArena.Style): TextLabel?
	if FxArena.rng:NextNumber() >= WHISTLE.Chance then
		return nil
	end
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Whistle"
	local fit = ScreenFit.Scale()
	billboard.Size = UDim2.fromOffset(180 * fit, 40 * fit)
	billboard.StudsOffset = ArenaScale.Vector(Vector3.new(0, style.size + 2.5, 0))
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.Enabled = false
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.FontFace = FX.Comic.Font
	label.TextColor3 = WHITE
	label.TextStrokeTransparency = 0.2
	label.TextStrokeColor3 = FX.Comic.Stroke
	label.TextSize = math.floor(WHISTLE.TextMin * fit)
	label.Text = FxArena.Pick(WHISTLE.Words)
	label.Parent = billboard
	billboard.Parent = tracer
	return label
end

local function lookOf(kind: string?, samples: { { number } }): KindLook
	local first, last = samples[1], samples[#samples]
	if first[1] == last[1] and first[2] == last[2] then
		return RESTING_LOOK
	end
	return if kind then KIND_LOOKS[kind] or DEFAULT_LOOK else DEFAULT_LOOK
end

local function finish(shell: Shell)
	local rider = shell.rider
	if rider and rider.Finish then
		local last = shell.samples[#shell.samples]
		local ok, err = pcall(rider.Finish, FxArena.World(last[1], last[2], 0))
		if not ok then
			log:Error("weapon kit Finish failed: %s; the shell's landing extras are skipped", tostring(err))
		end
	end
	shell.tracer.Transparency = 1
	if shell.body then
		shell.body:Destroy()
	end
	if shell.kit then
		FxVfx.StopKit(shell.kit)
	end
	if shell.light then
		shell.light.Enabled = false
	end
	for _, emitter in shell.emitters do
		emitter.Enabled = false
	end
	local whistle = shell.whistle
	if whistle and whistle.Parent then
		whistle.Parent:Destroy()
	end
	local tracer = shell.tracer
	task.delay(SHELL.TrailLifetime + 1, tracer.Destroy, tracer)
	if shell.ghost then
		FxGhosts.Draw(shell.userId, shell.samples, shell.style)
	end
end

local function updateWhistle(shell: Shell, elapsed: number, falling: boolean)
	local whistle = shell.whistle
	local billboard = if whistle then whistle.Parent :: BillboardGui? else nil
	if not whistle or not billboard then
		return
	end
	local remaining = shell.flight - elapsed
	local show = falling and remaining < WHISTLE.Seconds
	if billboard.Enabled ~= show then
		billboard.Enabled = show
	end
	if show then
		local closeness = 1 - remaining / WHISTLE.Seconds
		local size = WHISTLE.TextMin + (WHISTLE.TextMax - WHISTLE.TextMin) * closeness
		whistle.TextSize = math.floor(size * ScreenFit.Scale())
	end
end

local function move(shell: Shell, elapsed: number)
	local index = elapsed / STEP_SECONDS + 1
	local blend = 1 - math.clamp(elapsed / SHELL.MuzzleBlendSeconds, 0, 1)
	local offset = shell.depth + shell.muzzle * blend * blend
	local position = FxArena.SamplePosition(shell.samples, index) + offset
	local ahead = FxArena.SamplePosition(shell.samples, index + 0.5) + offset
	local heading = ahead - position
	local frame = if heading.Magnitude > 1e-3 then CFrame.lookAt(position, ahead) else CFrame.new(position)
	shell.tracer.CFrame = ArenaScale.OutFrame(frame)
	local body = shell.body
	if body then
		local nose = shell.nose
		local roll = if nose and heading.Magnitude > 1e-3
			then math.atan2(heading.Y, heading.X) - nose
			else elapsed * shell.tumble
		body:PivotTo(ArenaScale.OutFrame(CFrame.new(position) * CFrame.Angles(0, 0, roll)))
	end
	local kit = shell.kit
	if kit then
		-- A kit authored as a pointed projectile (an exhaust at its tail) carries NoseAngle and turns to fly nose-first.
		local kitNose = kit:GetAttribute(NOSE_ATTRIBUTE)
		local turn = if type(kitNose) == "number" and heading.Magnitude > 1e-3
			then math.atan2(heading.Y, heading.X) - math.rad(kitNose)
			else 0
		kit:PivotTo(ArenaScale.OutFrame(CFrame.new(position) * CFrame.Angles(0, 0, turn)))
	end
	shell.mesh.Scale = Vector3.one * (1 + math.sin(elapsed * SHELL.PulseSpeed) * SHELL.PulseAmount)
	updateWhistle(shell, elapsed, heading.Y < 0)
	local rider = shell.rider
	if rider and rider.Step then
		local ok, err = pcall(rider.Step, elapsed, position, body)
		if not ok then
			log:Error("weapon kit Step failed: %s; its in-flight effect stops for this shell", tostring(err))
			rider.Step = nil
		end
	end
end

local function tintBody(body: Model, color: Color3)
	for _, part in body:GetDescendants() do
		if part:IsA("BasePart") then
			part.Color = color
		end
	end
end

local function modelSource(names: { string }): Model?
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local models = assets and assets:FindFirstChild(WEAPON_MODELS)
	if not models then
		log:WarnOnce(WEAPON_MODELS, "ReplicatedStorage.%s.%s is missing: shells fly as plain blobs", ASSETS, WEAPON_MODELS)
		return nil
	end
	for _, name in names do
		local source = models:FindFirstChild(name)
		if source and source:IsA("Model") then
			return source
		end
	end
	return nil
end

-- The weapon's authored model flies in place of the glowing blob; the blob stays as an invisible carrier for
-- the trail, light and emitters. A kit can name another model, build one, or tint it.
local function weaponBody(
	weaponId: any,
	kind: string?,
	look: FxWeaponKits.Look,
	studs: number,
	container: Instance,
	level: number?
): (Model?, number?)
	if type(weaponId) ~= "string" then
		return nil, nil
	end
	local source: Model? = nil
	local body: Model? = nil
	if look.build then
		body = look.build()
	else
		local names = if look.model then { look.model } else { `{weaponId}_{kind or ""}`, weaponId }
		source = modelSource(names)
		body = if source then source:Clone() else nil
		if body and level then
			WeaponLevel.ShowParts(body, level)
		end
	end
	if not body then
		return nil, nil
	end
	if look.tint then
		tintBody(body, look.tint)
	end
	local extents = body:GetExtentsSize()
	body:ScaleTo(studs / math.max(extents.X, extents.Y, extents.Z, 0.1))
	ArenaScale.Fit(body)
	body.Parent = container
	local nose = (source or body):GetAttribute(NOSE_ATTRIBUTE)
	return body, if type(nose) == "number" then math.rad(nose) else nil
end

function FxShells.Reset(folder: Folder?)
	table.clear(shells)
	parent = folder
end

function FxShells.Launch(
	userId: number,
	samples: { { number } },
	flight: number,
	style: FxArena.Style,
	kind: string?,
	ghost: boolean?,
	weaponId: any,
	variant: number?,
	muzzle: Vector3?,
	level: number?,
	stars: number?
)
	local container = parent
	if not container then
		return
	end
	local look = lookOf(kind, samples)
	local weaponKit = FxWeaponKits.For(weaponId)
	local first, last = samples[1], samples[#samples]
	local info: FxWeaponKits.ShellInfo = {
		userId = userId,
		weaponId = weaponId,
		kind = kind or "Shell",
		variant = variant,
		samples = samples,
		flight = flight,
		style = style,
		resting = first[1] == last[1] and first[2] == last[2],
		level = level,
	}
	local custom = if weaponKit and weaponKit.Look then weaponKit.Look(info) or NO_LOOK else NO_LOOK
	local hidden = custom.hidden == true
	local trail = if custom.trail ~= nil then custom.trail else look.trail
	local width = style.size * look.scale * (custom.scale or 1) * SHELL.SizeScale
	local stretch = if trail then SHELL.Stretch else 1
	local size = Vector3.new(width, width, width * stretch)
	local start = CFrame.new(FxArena.SamplePosition(samples, 1))
	local tracer = SceneryParts.Blob("Shell", size, style.color, start, container, { material = Enum.Material.SmoothPlastic })
	local kit = if trail and not hidden then FxVfx.ShellKit(weaponId, width * MODEL_SIZE, start, container) else nil
	if trail and not kit and not hidden then
		addTrail(tracer, style, custom.trailColor)
	end
	if stars and stars > 0 and not hidden then
		addStarTrail(tracer, width, stars)
	end
	local body, nose = nil, nil
	if not hidden then
		body, nose = weaponBody(weaponId, kind, custom, width * MODEL_SIZE, container, level)
	end
	if body or hidden then
		tracer.Transparency = 1
	end
	table.insert(shells, {
		tracer = tracer,
		body = body,
		kit = kit,
		nose = nose,
		tumble = custom.spin or FxArena.rng:NextNumber(-TUMBLE_SPEED, TUMBLE_SPEED),
		mesh = tracer:FindFirstChildOfClass("SpecialMesh") :: SpecialMesh,
		light = if hidden then nil else addLight(tracer, style),
		whistle = if look.whistle and not hidden then addWhistle(tracer, style) else nil,
		samples = samples,
		start = FxArena.Clock(),
		flight = flight,
		style = style,
		userId = userId,
		ghost = ghost == true,
		emitters = if look.emitters and custom.emitters ~= false and not kit and not hidden
			then addEmitters(tracer, style)
			else {},
		rider = if weaponKit and weaponKit.Ride then weaponKit.Ride(info) else nil,
		depth = Vector3.new(0, 0, custom.depth or 0),
		muzzle = if muzzle then (muzzle - start.Position) * Vector3.new(1, 1, 0) else Vector3.zero,
	})
end

function FxShells.Step()
	local now = FxArena.Clock()
	for index = #shells, 1, -1 do
		local shell = shells[index]
		local elapsed = now - shell.start
		if elapsed >= shell.flight or not shell.tracer.Parent then
			finish(shell)
			table.remove(shells, index)
		else
			move(shell, elapsed)
		end
	end
end

return FxShells
