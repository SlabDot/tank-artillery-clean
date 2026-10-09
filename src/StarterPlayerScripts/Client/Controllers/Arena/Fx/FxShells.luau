--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local FxArena = require(script.Parent.FxArena)
local FxGhosts = require(script.Parent.FxGhosts)
local FxQuality = require(script.Parent.FxQuality)
local FxVfx = require(script.Parent.FxVfx)
local SceneryParts = require(script.Parent.SceneryParts)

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

type KindLook = { scale: number, trail: boolean, whistle: boolean, emitters: boolean }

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
}

local FxShells = {}

local shells: { Shell } = {}
local parent: Folder? = nil

local function addTrail(tracer: Part, style: FxArena.Style)
	local top = Instance.new("Attachment")
	top.Name = "TrailTop"
	top.Position = Vector3.new(0, style.trailWidth / 2, 0)
	top.Parent = tracer
	local bottom = Instance.new("Attachment")
	bottom.Name = "TrailBottom"
	bottom.Position = Vector3.new(0, -style.trailWidth / 2, 0)
	bottom.Parent = tracer
	local trail = Instance.new("Trail")
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = SHELL.TrailLifetime
	trail.LightEmission = 1
	trail.FaceCamera = true
	trail.MinLength = 0.1
	trail.Color = ColorSequence.new(style.color:Lerp(WHITE, 0.4), style.color:Lerp(style.smoke, 0.7))
	trail.Transparency = FxArena.Fade(0.05, 1)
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
	smoke.Parent = tracer

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "Sparks"
	sparks.Texture = SPARK_TEXTURE
	sparks.Rate = rate / 2
	sparks.Color = ColorSequence.new(style.color)
	sparks.LightEmission = 1
	sparks.Size = FxArena.Fade(style.size * 0.5, 0)
	sparks.Transparency = FxArena.Fade(0, 1)
	sparks.Lifetime = NumberRange.new(0.3, 0.6)
	sparks.Speed = NumberRange.new(2, 8)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Parent = tracer
	return { smoke, sparks }
end

local function addLight(tracer: Part, style: FxArena.Style): PointLight?
	if FxArena.quality.low then
		return nil
	end
	local light = Instance.new("PointLight")
	light.Color = style.color
	light.Range = SHELL.GlowRange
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
	billboard.Size = UDim2.fromOffset(180, 40)
	billboard.StudsOffset = Vector3.new(0, style.size + 2.5, 0)
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.Enabled = false
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = FX.Comic.Font
	label.TextColor3 = WHITE
	label.TextStrokeTransparency = 0.2
	label.TextStrokeColor3 = FX.Comic.Stroke
	label.TextSize = WHISTLE.TextMin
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
		whistle.TextSize = math.floor(WHISTLE.TextMin + (WHISTLE.TextMax - WHISTLE.TextMin) * closeness)
	end
end

local function move(shell: Shell, elapsed: number)
	local index = elapsed / STEP_SECONDS + 1
	local position = FxArena.SamplePosition(shell.samples, index)
	local ahead = FxArena.SamplePosition(shell.samples, index + 0.5)
	local heading = ahead - position
	shell.tracer.CFrame = if heading.Magnitude > 1e-3 then CFrame.lookAt(position, ahead) else CFrame.new(position)
	local body = shell.body
	if body then
		local nose = shell.nose
		local roll = if nose and heading.Magnitude > 1e-3
			then math.atan2(heading.Y, heading.X) - nose
			else elapsed * shell.tumble
		body:PivotTo(CFrame.new(position) * CFrame.Angles(0, 0, roll))
	end
	if shell.kit then
		shell.kit:PivotTo(CFrame.new(position))
	end
	shell.mesh.Scale = Vector3.one * (1 + math.sin(elapsed * SHELL.PulseSpeed) * SHELL.PulseAmount)
	updateWhistle(shell, elapsed, heading.Y < 0)
end

-- The weapon's authored model flies in place of the glowing blob; the blob stays as an invisible carrier for
-- the trail, light and emitters.
local function weaponBody(weaponId: any, studs: number, container: Instance): (Model?, number?)
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local models = assets and assets:FindFirstChild(WEAPON_MODELS)
	local source = if type(weaponId) == "string" and models then models:FindFirstChild(weaponId) else nil
	if not source or not source:IsA("Model") then
		return nil, nil
	end
	local body = source:Clone()
	local extents = body:GetExtentsSize()
	body:ScaleTo(studs / math.max(extents.X, extents.Y, extents.Z, 0.1))
	body.Parent = container
	local nose = source:GetAttribute(NOSE_ATTRIBUTE)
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
	weaponId: any
)
	local container = parent
	if not container then
		return
	end
	local look = lookOf(kind, samples)
	local width = style.size * look.scale
	local stretch = if look.trail then SHELL.Stretch else 1
	local size = Vector3.new(width, width, width * stretch)
	local start = CFrame.new(FxArena.SamplePosition(samples, 1))
	local tracer = SceneryParts.Blob("Shell", size, style.color, start, container, { material = Enum.Material.Neon })
	local kit = if look.trail then FxVfx.ShellKit(weaponId, width * MODEL_SIZE, start, container) else nil
	if look.trail and not kit then
		addTrail(tracer, style)
	end
	local body, nose = weaponBody(weaponId, width * MODEL_SIZE, container)
	if body then
		tracer.Transparency = 1
	end
	table.insert(shells, {
		tracer = tracer,
		body = body,
		kit = kit,
		nose = nose,
		tumble = FxArena.rng:NextNumber(-TUMBLE_SPEED, TUMBLE_SPEED),
		mesh = tracer:FindFirstChildOfClass("SpecialMesh") :: SpecialMesh,
		light = addLight(tracer, style),
		whistle = if look.whistle then addWhistle(tracer, style) else nil,
		samples = samples,
		start = os.clock(),
		flight = flight,
		style = style,
		userId = userId,
		ghost = ghost == true,
		emitters = if look.emitters and not kit then addEmitters(tracer, style) else {},
	})
end

function FxShells.Step()
	local now = os.clock()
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
