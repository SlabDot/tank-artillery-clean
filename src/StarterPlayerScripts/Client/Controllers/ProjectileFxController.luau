--!strict
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)

local ArenaState = Packet("ArenaState")
local ShotFired = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local TankUpdate = Packet("TankUpdate")
local TurnState = Packet("TurnState")
local RoundState = Packet("RoundState")

local FX = SceneryConfig.Fx
local WORDS: { [string]: { string } } = FX.Words
local WORD_COLORS: { [string]: Color3 } = FX.WordColors
local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local SHAKE_BIND = "ArenaFxShake"
local GHOST_STEP = 0.1
local FADE_SECONDS = 0.35
local HULL_LIFT = 1.5
local POP_HEIGHT = 8
local WORD_HEIGHT = 13
local LABEL_Z = 2
local SCORCH_LIFT = 0.1
local SCORCH_OVERHANG = 0.8
local POP_SECONDS = 0.2
local SETTLE_SECONDS = 0.15
local WHITE = Color3.new(1, 1, 1)
local OUT = Enum.EasingDirection.Out
local QUAD = Enum.EasingStyle.Quad

type Style = { color: Color3, size: number, trailWidth: number, smoke: Color3 }
type Shell = {
	tracer: Part,
	mesh: SpecialMesh,
	light: PointLight,
	whistle: TextLabel?,
	samples: { { number } },
	start: number,
	flight: number,
	style: Style,
	userId: number,
	emitters: { ParticleEmitter },
}
type Bit = {
	part: Part,
	position: Vector3,
	velocity: Vector3,
	gravity: number,
	age: number,
	life: number,
	spinX: number,
	spinY: number,
	grounded: boolean,
}
type Ghost = { folder: Folder, born: number }
type Streak = { part: Part, x: number, speedMul: number, baseLength: number }
type TankSpot = { x: number, y: number, alive: boolean }
type HitRow = { userId: number, spot: TankSpot, damage: number, lethal: boolean }

local ProjectileFxController = {}

local player = Players.LocalPlayer
local janitor = Janitor.new()
local rng = Random.new()
local folder: Folder? = nil
local flashFrame: Frame? = nil
local origin = Vector3.zero
local heights: Terrain.Heights = {}
local tankSpots: { [number]: TankSpot } = {}
local inArena = false
local wind = 0
local shells: { Shell } = {}
local bits: { Bit } = {}
local ghosts: { [number]: Ghost } = {}
local streaks: { Streak } = {}
local scorches: { [number]: Part } = {}
local streaksShown = 0
local ghostClock = 0
local slowUntil = 0
local lastShooter = 0
local grassColor = FX.DebrisColors[#FX.DebrisColors]
local shake = { amplitude = 0, startedAt = 0 }
local punch = { amount = 0, startedAt = 0 }
local shakeBound = false
local lastStyle: Style = FX.Weapons[FX.DefaultWeapon]

local function world(x: number, y: number, z: number): Vector3
	return origin + Vector3.new(x, y, z)
end

local function pick<T>(list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

local function styleOf(weaponId: any): Style
	local key = if type(weaponId) == "string" and FX.Weapons[weaponId] then weaponId else FX.DefaultWeapon
	return FX.Weapons[key]
end

local function tween(
	instance: Instance,
	seconds: number,
	goal: { [string]: any },
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?,
	delay: number?
)
	local info = TweenInfo.new(seconds, style or QUAD, direction or OUT, 0, false, delay or 0)
	TweenService:Create(instance, info, goal):Play()
end

local function makePart(size: Vector3, color: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Size = size
	part.Color = color
	part.Parent = parent
	return part
end

local function anchorAt(position: Vector3, lifetime: number): Part?
	local container = folder
	if not container then
		return nil
	end
	local anchor = makePart(Vector3.one * 0.2, WHITE, container)
	anchor.Transparency = 1
	anchor.Position = position
	Debris:AddItem(anchor, lifetime)
	return anchor
end

local function glowBall(position: Vector3, diameter: number, color: Color3, lifetime: number): Part?
	local container = folder
	if not container then
		return nil
	end
	local ball = makePart(Vector3.one * diameter, color, container)
	ball.Shape = Enum.PartType.Ball
	ball.Material = Enum.Material.Neon
	ball.Position = position
	Debris:AddItem(ball, lifetime)
	return ball
end

local function readSamples(data: any): { { number } }?
	if type(data) ~= "table" or #data < 2 or #data > 600 then
		return nil
	end
	for _, sample in data do
		if type(sample) ~= "table" or type(sample[1]) ~= "number" or type(sample[2]) ~= "number" then
			return nil
		end
	end
	return data
end

local function samplePosition(samples: { { number } }, index: number): Vector3
	local low = math.clamp(math.floor(index), 1, #samples)
	local high = math.min(low + 1, #samples)
	local t = math.clamp(index - low, 0, 1)
	local a, b = samples[low], samples[high]
	return world(a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, 0)
end

local function fadeSequence(from: number, to: number): NumberSequence
	return NumberSequence.new({ NumberSequenceKeypoint.new(0, from), NumberSequenceKeypoint.new(1, to) })
end

local function sizeSequence(from: number, to: number): NumberSequence
	return NumberSequence.new({ NumberSequenceKeypoint.new(0, from), NumberSequenceKeypoint.new(1, to) })
end

local function burst(
	position: Vector3,
	count: number,
	properties: { [string]: any },
	lifetime: number,
	direction: Vector3?
)
	local anchor = anchorAt(position, lifetime + 0.5)
	if not anchor then
		return
	end
	if direction then
		anchor.CFrame = CFrame.lookAt(position, position + direction)
	end

	local emitter = Instance.new("ParticleEmitter")
	emitter.Rate = 0
	emitter.EmissionDirection = Enum.NormalId.Front
	emitter.Texture = SMOKE_TEXTURE
	for name, value in properties do
		(emitter :: any)[name] = value
	end
	emitter.Parent = anchor
	emitter:Emit(count)
end

local function spawnBit(
	position: Vector3,
	velocity: Vector3,
	size: Vector3,
	color: Color3,
	life: number,
	gravity: number,
	neon: boolean,
	grounded: boolean
)
	local container = folder
	if not container or #bits >= FX.BitBudget then
		return
	end
	local part = makePart(size, color, container)
	if neon then
		part.Material = Enum.Material.Neon
	end
	part.Position = position
	table.insert(bits, {
		part = part,
		position = position,
		velocity = velocity,
		gravity = gravity,
		age = 0,
		life = life,
		spinX = rng:NextNumber(-9, 9),
		spinY = rng:NextNumber(-9, 9),
		grounded = grounded,
	})
end

local function stopShake()
	if shakeBound then
		RunService:UnbindFromRenderStep(SHAKE_BIND)
		shakeBound = false
	end
	shake.amplitude = 0
	punch.amount = 0
end

local function shakeLeft(now: number): number
	return math.max(0, 1 - (now - shake.startedAt) / FX.ShakeSeconds)
end

local function punchLeft(now: number): number
	return math.max(0, 1 - (now - punch.startedAt) / FX.PunchSeconds)
end

local function stepShake()
	local camera = Workspace.CurrentCamera
	local now = os.clock()
	local shaking, punching = shakeLeft(now), punchLeft(now)
	if not camera or (shaking <= 0 and punching <= 0) then
		stopShake()
		return
	end
	local phase = (now - shake.startedAt) * FX.ShakeFrequency
	local amount = shake.amplitude * shaking ^ 2
	local offset = Vector3.new(
		math.noise(phase, 1.7) * 2 * amount,
		math.noise(phase, 8.3) * 2 * amount,
		-punch.amount * punching ^ 3
	)
	camera.CFrame = camera.CFrame * CFrame.new(offset)
end

local function bindShake()
	if not shakeBound then
		shakeBound = true
		RunService:BindToRenderStep(SHAKE_BIND, Enum.RenderPriority.Last.Value, stepShake)
	end
end

local function addShake(amplitude: number)
	local now = os.clock()
	local remaining = if shakeBound then shake.amplitude * shakeLeft(now) else 0
	shake.amplitude = math.max(math.min(amplitude, FX.ShakeMax), remaining)
	shake.startedAt = now
	bindShake()
end

local function addPunch(amount: number)
	local now = os.clock()
	local remaining = if shakeBound then punch.amount * punchLeft(now) else 0
	punch.amount = math.max(amount, remaining)
	punch.startedAt = now
	bindShake()
end

local function screenFlash()
	local frame = flashFrame
	if not frame then
		return
	end
	frame.BackgroundTransparency = FX.ScreenFlashTransparency
	tween(frame, FX.ScreenFlashSeconds, { BackgroundTransparency = 1 })
end

local function ringFx(
	position: Vector3,
	fromStuds: number,
	toStuds: number,
	color: Color3,
	seconds: number,
	thickness: number,
	delay: number
)
	local anchor = anchorAt(position, delay + seconds + 0.2)
	if not anchor then
		return
	end
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromScale(fromStuds, fromStuds)
	billboard.LightInfluence = 0
	billboard.Adornee = anchor
	billboard.Parent = anchor

	local frame = Instance.new("Frame")
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(1, 1)
	frame.Parent = billboard
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = color:Lerp(WHITE, 0.5)
	stroke.Thickness = thickness
	stroke.Parent = frame

	tween(billboard, seconds, { Size = UDim2.fromScale(toStuds, toStuds) }, QUAD, OUT, delay)
	tween(stroke, seconds, { Transparency = 1, Thickness = 1 }, QUAD, OUT, delay)
end

local function comicLabel(
	position: Vector3,
	text: string,
	color: Color3,
	textSize: number,
	popScale: number,
	tilt: number,
	seconds: number
)
	local anchor = anchorAt(position, seconds + 0.4)
	if not anchor then
		return
	end
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(math.max(160, #text * textSize * 0.8), textSize * 1.8)
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.Adornee = anchor
	billboard.Parent = anchor

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = FX.ComicFont
	label.TextSize = textSize
	label.TextColor3 = color
	label.Text = text
	label.Rotation = rng:NextNumber(-tilt, tilt)
	label.Parent = billboard

	local stroke = Instance.new("UIStroke")
	stroke.Color = FX.ComicStroke
	stroke.Thickness = math.max(2, textSize / 12)
	stroke.Parent = label

	local scale = Instance.new("UIScale")
	scale.Scale = 0
	scale.Parent = label

	tween(scale, POP_SECONDS, { Scale = popScale }, Enum.EasingStyle.Back)
	task.delay(POP_SECONDS, function()
		if scale.Parent then
			tween(scale, SETTLE_SECONDS, { Scale = 1 }, QUAD, Enum.EasingDirection.InOut)
		end
	end)
	tween(label, seconds, { Rotation = label.Rotation * 0.25 }, Enum.EasingStyle.Elastic)
	tween(anchor, seconds, { Position = position + Vector3.new(0, FX.DamageRiseStuds, 0) })
	local fadeDelay = seconds * 0.6
	tween(label, seconds * 0.4, { TextTransparency = 1 }, Enum.EasingStyle.Linear, Enum.EasingDirection.In, fadeDelay)
	tween(stroke, seconds * 0.4, { Transparency = 1 }, Enum.EasingStyle.Linear, Enum.EasingDirection.In, fadeDelay)
end

local function damageColor(damage: number, lethal: boolean): Color3
	local colors = FX.DamageColors
	if lethal then
		return colors.Kill
	elseif damage >= FX.DamageBig then
		return colors.Big
	elseif damage >= FX.DamageSmall then
		return colors.Mid
	end
	return colors.Small
end

local function popNumber(position: Vector3, damage: number, lethal: boolean)
	local weight = math.clamp(damage / FX.DamageBig, 0, 1)
	local size = math.floor(FX.DamageMinTextSize + (FX.DamageMaxTextSize - FX.DamageMinTextSize) * weight)
	local popScale = 1 + (FX.DamagePopScale - 1) * math.max(weight, if lethal then 1 else 0)
	comicLabel(position, `-{damage}`, damageColor(damage, lethal), size, popScale, FX.DamageTilt, FX.DamageSeconds)
end

local function popWord(position: Vector3, kind: string, big: boolean)
	local words = WORDS[kind]
	local color = WORD_COLORS[kind]
	if not words or not color then
		return
	end
	local size = if big then FX.WordBigTextSize else FX.WordTextSize
	comicLabel(position, pick(words), color, size, if big then 1.4 else 1.2, FX.WordTilt, FX.WordSeconds)
end

local function starBurst(position: Vector3)
	local anchor = anchorAt(position, FX.StarBurstSeconds + 0.2)
	if not anchor then
		return
	end
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromScale(2, 2)
	billboard.LightInfluence = 0
	billboard.Adornee = anchor
	billboard.Parent = anchor

	local offset = rng:NextNumber(0, 180 / FX.StarRays)
	for index = 1, FX.StarRays do
		local ray = Instance.new("Frame")
		ray.AnchorPoint = Vector2.new(0.5, 0.5)
		ray.Position = UDim2.fromScale(0.5, 0.5)
		ray.Size = UDim2.fromScale(if index % 2 == 0 then 0.05 else 0.08, if index % 2 == 0 then 0.7 else 1)
		ray.Rotation = offset + (index - 1) * 180 / FX.StarRays
		ray.BorderSizePixel = 0
		ray.BackgroundColor3 = FX.StarColors[(index - 1) % #FX.StarColors + 1]
		ray.Parent = billboard
		tween(ray, FX.StarBurstSeconds, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
	end
	local reach = FX.StarBurstStuds
	tween(billboard, FX.StarBurstSeconds, { Size = UDim2.fromScale(reach, reach) }, Enum.EasingStyle.Quart)

	for index = 1, FX.StarBits do
		local theta = (index / FX.StarBits) * math.pi * 2 + rng:NextNumber(-0.2, 0.2)
		local speed = rng:NextNumber(18, 30)
		spawnBit(
			position,
			Vector3.new(math.cos(theta) * speed, math.sin(theta) * speed, 0),
			Vector3.one * 0.5,
			pick(FX.StarColors),
			rng:NextNumber(0.4, 0.6),
			15,
			true,
			false
		)
	end
end

local function muzzleFx(userId: number, samples: { { number } }, angle: any, style: Style)
	local position = samplePosition(samples, 1)
	local direction = if type(angle) == "number"
		then Vector3.new(math.cos(math.rad(angle)), math.sin(math.rad(angle)), 0)
		else (samplePosition(samples, 2) - position).Unit

	local flash = glowBall(position, 0.6, Color3.fromRGB(255, 240, 200):Lerp(style.color, 0.3), FX.MuzzleFlashSeconds + 0.1)
	if not flash then
		return
	end
	tween(flash, FX.MuzzleFlashSeconds, { Size = Vector3.one * FX.MuzzleFlashSize * style.size / 1.3, Transparency = 1 })
	ringFx(position, style.size, style.size * 5, style.smoke, FX.MuzzlePuffRingSeconds, 3, 0)

	for _ = 1, FX.MuzzleSparks do
		local spread = Vector3.new(rng:NextNumber(-0.5, 0.5), rng:NextNumber(-0.5, 0.5), rng:NextNumber(-0.3, 0.3))
		spawnBit(
			position,
			(direction + spread).Unit * rng:NextNumber(14, 34),
			Vector3.one * 0.35,
			style.color,
			rng:NextNumber(0.25, 0.5),
			40,
			true,
			false
		)
	end

	burst(position, FX.MuzzleSmoke, {
		Color = ColorSequence.new(style.smoke),
		Size = sizeSequence(1.2 * style.size, 4.5 * style.size),
		Transparency = fadeSequence(0.35, 1),
		Lifetime = NumberRange.new(0.7, 1.5),
		Speed = NumberRange.new(4, 12),
		SpreadAngle = Vector2.new(28, 28),
		Acceleration = Vector3.new(wind * 0.4, 3, 0),
		Drag = 2,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-40, 40),
	}, 1.5, direction)

	local spot = tankSpots[userId]
	if spot then
		local back = Vector3.new(if direction.X >= 0 then -1 else 1, 0.25, 0)
		burst(world(spot.x, spot.y + 0.3, 0), FX.RecoilDust, {
			Color = ColorSequence.new(FX.DebrisColors[1]:Lerp(WHITE, 0.35)),
			Size = sizeSequence(1, 3.5),
			Transparency = fadeSequence(0.4, 1),
			Lifetime = NumberRange.new(0.5, 1),
			Speed = NumberRange.new(6, 14),
			SpreadAngle = Vector2.new(20, 60),
			Drag = 3,
		}, 1, back)
	end
	addShake(FX.MuzzleKick)
end

local function startShell(userId: number, samples: { { number } }, flight: number, style: Style)
	local container = folder
	if not container then
		return
	end
	local tracer = makePart(Vector3.new(style.size, style.size, style.size * FX.ShellStretch), style.color, container)
	tracer.Material = Enum.Material.Neon
	tracer.Position = samplePosition(samples, 1)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = tracer

	local light = Instance.new("PointLight")
	light.Color = style.color
	light.Range = FX.ShellGlowRange
	light.Brightness = FX.ShellGlowBrightness
	light.Parent = tracer

	local top = Instance.new("Attachment")
	top.Position = Vector3.new(0, style.trailWidth / 2, 0)
	top.Parent = tracer
	local bottom = Instance.new("Attachment")
	bottom.Position = Vector3.new(0, -style.trailWidth / 2, 0)
	bottom.Parent = tracer
	local trail = Instance.new("Trail")
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = FX.TrailLifetime
	trail.LightEmission = 1
	trail.FaceCamera = true
	trail.MinLength = 0.1
	trail.Color = ColorSequence.new(style.color:Lerp(WHITE, 0.4), style.color:Lerp(style.smoke, 0.7))
	trail.Transparency = fadeSequence(0.05, 1)
	trail.WidthScale = sizeSequence(1, 0)
	trail.Parent = tracer

	local smoke = Instance.new("ParticleEmitter")
	smoke.Texture = SMOKE_TEXTURE
	smoke.Rate = FX.TrailRate
	smoke.Color = ColorSequence.new(style.smoke)
	smoke.Size = sizeSequence(style.size * 0.9, style.size * 2.4)
	smoke.Transparency = fadeSequence(0.45, 1)
	smoke.Lifetime = NumberRange.new(0.5, 0.9)
	smoke.Speed = NumberRange.new(0.5, 2)
	smoke.SpreadAngle = Vector2.new(180, 180)
	smoke.Parent = tracer

	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = SPARK_TEXTURE
	sparks.Rate = FX.TrailRate / 2
	sparks.Color = ColorSequence.new(style.color)
	sparks.LightEmission = 1
	sparks.Size = sizeSequence(style.size * 0.5, 0)
	sparks.Transparency = fadeSequence(0, 1)
	sparks.Lifetime = NumberRange.new(0.3, 0.6)
	sparks.Speed = NumberRange.new(2, 8)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Parent = tracer

	local whistle: TextLabel? = nil
	if rng:NextNumber() < FX.WhistleChance then
		local billboard = Instance.new("BillboardGui")
		billboard.Size = UDim2.fromOffset(180, 40)
		billboard.StudsOffset = Vector3.new(0, style.size + 2.5, 0)
		billboard.AlwaysOnTop = true
		billboard.LightInfluence = 0
		billboard.Enabled = false
		billboard.Parent = tracer
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Font = FX.ComicFont
		label.TextColor3 = WHITE
		label.TextStrokeTransparency = 0.2
		label.TextStrokeColor3 = FX.ComicStroke
		label.TextSize = FX.WhistleTextMin
		label.Text = pick(FX.WhistleWords)
		label.Parent = billboard
		whistle = label
	end

	table.insert(shells, {
		tracer = tracer,
		mesh = mesh,
		light = light,
		whistle = whistle,
		samples = samples,
		start = os.clock(),
		flight = flight,
		style = style,
		userId = userId,
		emitters = { smoke, sparks },
	})
end

local function drawGhost(userId: number, samples: { { number } }, style: Style)
	local container = folder
	if not container then
		return
	end
	local previous = ghosts[userId]
	if previous then
		previous.folder:Destroy()
	end

	local ghostFolder = Instance.new("Folder")
	ghostFolder.Name = `Ghost_{userId}`
	ghostFolder.Parent = container
	local stride = math.max(FX.GhostMinStride, math.ceil(#samples / (FX.GhostMaxDashes * 2)))
	for index = 1, #samples - stride, stride * 2 do
		local a = samplePosition(samples, index)
		local b = samplePosition(samples, index + stride)
		local dash = makePart(Vector3.new(FX.GhostThickness, FX.GhostThickness, (b - a).Magnitude), style.color, ghostFolder)
		dash.Material = Enum.Material.Neon
		dash.Transparency = FX.GhostStartTransparency
		dash.CFrame = CFrame.lookAt((a + b) / 2, b)
	end
	ghosts[userId] = { folder = ghostFolder, born = os.clock() }
end

local function finishShell(shell: Shell)
	shell.tracer.Transparency = 1
	shell.light.Enabled = false
	for _, emitter in shell.emitters do
		emitter.Enabled = false
	end
	local whistle = shell.whistle
	if whistle and whistle.Parent then
		whistle.Parent:Destroy()
	end
	Debris:AddItem(shell.tracer, FX.TrailLifetime + 1)
	drawGhost(shell.userId, shell.samples, shell.style)
end

local function fireballAt(position: Vector3, radius: number, color: Color3, delay: number)
	local flash = glowBall(position, radius * FX.FlashScale * 0.5, WHITE, delay + FX.LightSeconds + 0.1)
	if flash then
		tween(flash, FX.FlashSeconds, { Size = Vector3.one * radius * FX.FlashScale, Transparency = 1 }, QUAD, OUT, delay)
		local light = Instance.new("PointLight")
		light.Color = FX.FireballHot
		light.Range = math.min(60, radius * FX.LightRangePerRadius)
		light.Brightness = FX.LightBrightness
		light.Parent = flash
		tween(light, FX.LightSeconds, { Brightness = 0 }, QUAD, OUT, delay)
	end

	local fireball = glowBall(position, radius * 0.4, color, delay + FX.FireballSeconds + 0.1)
	if fireball then
		fireball.Transparency = 0.15
		tween(fireball, FX.FireballSeconds, { Size = Vector3.one * radius * 2.1, Transparency = 1 }, QUAD, OUT, delay)
	end

	local core = glowBall(position, radius * 0.3, Color3.fromRGB(255, 250, 230), delay + FX.FireballSeconds)
	if core then
		tween(core, FX.FireballSeconds * 0.6, { Size = Vector3.one * radius * 1.2, Transparency = 1 }, QUAD, OUT, delay)
	end

	for index = 1, FX.FireballPuffs do
		local offset = Vector3.new(rng:NextNumber(-0.5, 0.5) * radius, rng:NextNumber(-0.2, 0.6) * radius, rng:NextNumber(-1, 1))
		local puffDelay = delay + index * 0.04
		local seconds = FX.FireballSeconds * rng:NextNumber(0.8, 1.2)
		local puff = glowBall(position + offset, radius * 0.25, color:Lerp(FX.FireballHot, rng:NextNumber()), puffDelay + seconds + 0.1)
		if puff then
			puff.Transparency = 0.1
			tween(puff, seconds, { Size = Vector3.one * radius * rng:NextNumber(0.8, 1.2), Transparency = 1 }, QUAD, OUT, puffDelay)
		end
	end
end

local function smokeAt(position: Vector3, scale: number, count: number)
	burst(position, count, {
		Color = ColorSequence.new(Color3.fromRGB(70, 66, 64), Color3.fromRGB(150, 146, 142)),
		Size = sizeSequence(3 * scale, 9 * scale),
		Transparency = fadeSequence(0.4, 1),
		Lifetime = NumberRange.new(FX.BlastSmokeLife * 0.6, FX.BlastSmokeLife),
		Speed = NumberRange.new(3, 9),
		SpreadAngle = Vector2.new(40, 40),
		Acceleration = Vector3.new(wind * 0.5, 5, 0),
		Drag = 1.5,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-25, 25),
	}, FX.BlastSmokeLife, Vector3.yAxis)
end

local function chunkColor(): Color3
	if rng:NextNumber() < FX.DebrisGrassShare then
		return grassColor
	end
	return pick(FX.DebrisColors)
end

local function blastFx(x: number, y: number, radius: number, crater: number, style: Style, delay: number)
	local position = world(x, y, 0)
	fireballAt(position, radius, style.color, delay)
	ringFx(position, radius * 0.4, radius * 3.6, style.color, FX.RingSeconds, FX.RingStroke, delay)
	ringFx(position, radius * 0.3, radius * 2.4, WHITE, FX.RingSeconds * 0.6, FX.RingStroke * 0.6, delay)

	local count = math.min(FX.DebrisMax, math.floor(crater * FX.DebrisPerRadius))
	for _ = 1, count do
		local theta = math.rad(rng:NextNumber(15, 165))
		local speed = rng:NextNumber(FX.DebrisSpeedMin, FX.DebrisSpeedMax) * (0.7 + radius / 40)
		local size = rng:NextNumber(FX.DebrisSizeMin, FX.DebrisSizeMax)
		local start = position
			+ Vector3.new(rng:NextNumber(-0.5, 0.5) * crater, rng:NextNumber(-0.3, 0.3) * crater, rng:NextNumber(-1, 2))
		spawnBit(
			start,
			Vector3.new(math.cos(theta) * speed, math.sin(theta) * speed, rng:NextNumber(-3, 3)),
			Vector3.new(size, size * rng:NextNumber(0.6, 1), size),
			chunkColor(),
			FX.DebrisLife * rng:NextNumber(0.8, 1.2),
			FX.DebrisGravity,
			false,
			true
		)
	end

	for _ = 1, FX.EmberCount do
		local theta = math.rad(rng:NextNumber(20, 160))
		local speed = rng:NextNumber(25, 55)
		spawnBit(
			position,
			Vector3.new(math.cos(theta) * speed, math.sin(theta) * speed, rng:NextNumber(-2, 2)),
			Vector3.one * rng:NextNumber(0.25, 0.45),
			FX.EmberColor:Lerp(FX.FireballHot, rng:NextNumber()),
			rng:NextNumber(0.6, 1.1),
			35,
			true,
			false
		)
	end

	local scale = radius / 12
	local dust = ColorSequence.new(FX.DebrisColors[1]:Lerp(WHITE, 0.2))
	burst(position, FX.DustPuff, {
		Color = dust,
		Size = sizeSequence(2 * scale, 7 * scale),
		Transparency = fadeSequence(0.3, 1),
		Lifetime = NumberRange.new(0.6, 1.3),
		Speed = NumberRange.new(10, 26),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 3,
	}, 1.3)
	for _, side in { -1, 1 } do
		burst(position, FX.DustSkirt, {
			Color = dust,
			Size = sizeSequence(1.5 * scale, 5 * scale),
			Transparency = fadeSequence(0.35, 1),
			Lifetime = NumberRange.new(0.7, 1.4),
			Speed = NumberRange.new(18, 34),
			SpreadAngle = Vector2.new(12, 12),
			Drag = 4,
		}, 1.4, Vector3.new(side, 0.15, 0))
	end
	smokeAt(position, scale, FX.BlastSmoke)
end

local function clearScorch(first: number, last: number)
	for column = first, last do
		local part = scorches[column]
		if part then
			part:Destroy()
			scorches[column] = nil
		end
	end
end

local function scorch(x: number, crater: number)
	local container = folder
	if not container then
		return
	end
	local width = ArenaConfig.ColumnWidth
	local hold, fade = FX.ScorchHoldSeconds, FX.ScorchFadeSeconds
	for column = Terrain.ColumnOf(x - crater), Terrain.ColumnOf(x + crater) do
		local center = Terrain.ColumnCenter(column)
		local closeness = 1 - math.abs(center - x) / (crater + width)
		local top = heights[column]
		if closeness > 0 and type(top) == "number" then
			clearScorch(column, column)
			local rise = Terrain.HeightAt(heights, center + width / 2) - Terrain.HeightAt(heights, center - width / 2)
			local tilt = math.atan2(rise, width)
			local size = Vector3.new(width / math.cos(tilt), FX.ScorchThickness, ArenaConfig.Depth + SCORCH_OVERHANG)
			local part = makePart(size, FX.ScorchColor, container)
			local surface = Terrain.HeightAt(heights, center)
			part.CFrame = CFrame.new(world(center, surface - FX.ScorchThickness / 2 + SCORCH_LIFT, 0))
				* CFrame.Angles(0, 0, tilt)
			part.Transparency = FX.ScorchTransparency + (1 - FX.ScorchTransparency) * (1 - closeness) ^ 2
			tween(part, fade, { Transparency = 1 }, Enum.EasingStyle.Linear, Enum.EasingDirection.In, hold)
			Debris:AddItem(part, hold + fade + 0.1)
			scorches[column] = part
		end
	end
end

local function killBoom(spot: TankSpot)
	local position = world(spot.x, spot.y + HULL_LIFT, 1)
	local radius = FX.KillBoomRadius
	fireballAt(position, radius, FX.EmberColor, 0)
	starBurst(world(spot.x, spot.y + HULL_LIFT, 3))
	for _ = 1, FX.KillScrap do
		local theta = math.rad(rng:NextNumber(30, 150))
		local speed = rng:NextNumber(20, 42)
		local size = rng:NextNumber(0.6, 1.5)
		spawnBit(
			position,
			Vector3.new(math.cos(theta) * speed, math.sin(theta) * speed, rng:NextNumber(-3, 3)),
			Vector3.new(size, size * 0.5, size * rng:NextNumber(0.8, 1.6)),
			pick(FX.KillScrapColors),
			FX.DebrisLife * 1.3,
			FX.DebrisGravity,
			false,
			true
		)
	end
	smokeAt(position, radius / 12, math.ceil(FX.BlastSmoke / 2))
	addShake(radius * FX.ShakePerRadius * FX.ShakeBigBonus)
end

local function wordKind(rows: { HitRow }, direct: boolean): (string, boolean)
	local killed, big, selfOnly = false, false, true
	for _, row in rows do
		killed = killed or row.lethal
		big = big or row.damage >= FX.DamageBig
		selfOnly = selfOnly and row.userId == lastShooter
	end
	if killed then
		return "Kill", true
	elseif selfOnly then
		return "Self", false
	elseif direct then
		return "Direct", true
	elseif big then
		return "Big", true
	end
	return "Small", false
end

local function hitFeedback(x: number, y: number, rows: { HitRow }, closeSpots: { TankSpot }, direct: boolean)
	if not inArena then
		return
	end
	local worst: HitRow? = nil
	for _, row in rows do
		popNumber(world(row.spot.x, row.spot.y + POP_HEIGHT, LABEL_Z), row.damage, row.lethal)
		if not worst or row.damage > worst.damage then
			worst = row
		end
		if row.lethal then
			local spot = row.spot
			task.delay(FX.KillBoomDelay, function()
				if inArena then
					killBoom(spot)
				end
			end)
		end
	end

	for _, spot in closeSpots do
		popWord(world(spot.x, spot.y + POP_HEIGHT, LABEL_Z), "Close", false)
	end

	if worst then
		local kind, big = wordKind(rows, direct)
		local spot = worst.spot
		popWord(world(spot.x, spot.y + WORD_HEIGHT, LABEL_Z), kind, big)
		if big then
			starBurst(world(spot.x, spot.y + HULL_LIFT, 3))
		end
		if kind == "Kill" then
			screenFlash()
			addPunch(FX.PunchStuds)
		end
	elseif #closeSpots == 0 and rng:NextNumber() < FX.MissWordChance then
		popWord(world(x, y + 6, LABEL_Z), "Miss", false)
	end
end

local function updateStreakSizes()
	local strength = math.min(1, math.abs(wind) / ArenaConfig.WindMax)
	streaksShown = if math.abs(wind) < FX.WindStreakMinWind then 0 else math.ceil(#streaks * strength)
	for index, streak in streaks do
		local active = index <= streaksShown
		streak.part.Transparency = if active then FX.WindStreakTransparency else 1
		streak.part.Size = Vector3.new(streak.baseLength * (0.5 + strength), 0.12, 0.12)
	end
end

local function buildStreaks(container: Instance)
	for _ = 1, FX.WindStreakCount do
		local part = makePart(Vector3.new(1, 0.12, 0.12), Color3.fromRGB(240, 246, 255), container)
		part.Material = Enum.Material.Neon
		part.Transparency = 1
		local x = rng:NextNumber(-0.5, 0.5) * FX.WindStreakSpan + Terrain.Width() / 2
		part.Position = world(x, rng:NextNumber(FX.WindStreakMinY, FX.WindStreakMaxY), rng:NextNumber(FX.WindStreakZMin, FX.WindStreakZMax))
		table.insert(streaks, {
			part = part,
			x = x,
			speedMul = rng:NextNumber(0.7, 1.4),
			baseLength = FX.WindStreakLength * rng:NextNumber(0.6, 1.4),
		})
	end
	updateStreakSizes()
end

local function buildFlash()
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return
	end
	local screen = Instance.new("ScreenGui")
	screen.Name = "ArenaFxFlash"
	screen.IgnoreGuiInset = true
	screen.ResetOnSpawn = false
	screen.Parent = playerGui
	janitor:Add(screen, "Destroy")

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = WHITE
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Active = false
	frame.Parent = screen
	flashFrame = frame
end

local function updateBits(dt: number)
	if os.clock() < slowUntil then
		dt *= FX.SlowMoScale
	end
	for index = #bits, 1, -1 do
		local bit = bits[index]
		bit.age += dt
		if bit.age >= bit.life then
			bit.part:Destroy()
			table.remove(bits, index)
		else
			local velocity = bit.velocity - Vector3.new(0, bit.gravity * dt, 0)
			local position = bit.position + velocity * dt
			if bit.grounded and velocity.Y < 0 and position.Y - origin.Y <= Terrain.HeightAt(heights, position.X - origin.X) then
				velocity = Vector3.zero
				position = Vector3.new(position.X, bit.position.Y, position.Z)
				bit.grounded = false
				bit.life = math.min(bit.life, bit.age + FADE_SECONDS)
				bit.spinX, bit.spinY = 0, 0
			end
			bit.velocity, bit.position = velocity, position
			bit.part.CFrame = CFrame.new(position) * CFrame.Angles(bit.spinX * bit.age, bit.spinY * bit.age, 0)
			local remaining = bit.life - bit.age
			if remaining < FADE_SECONDS then
				bit.part.Transparency = 1 - remaining / FADE_SECONDS
			end
		end
	end
end

local function moveShell(shell: Shell, elapsed: number, stepSeconds: number)
	local index = elapsed / stepSeconds + 1
	local position = samplePosition(shell.samples, index)
	local ahead = samplePosition(shell.samples, index + 0.5)
	local heading = ahead - position
	shell.tracer.CFrame = if heading.Magnitude > 1e-3 then CFrame.lookAt(position, ahead) else CFrame.new(position)
	shell.mesh.Scale = Vector3.one * (1 + math.sin(elapsed * FX.ShellPulseSpeed) * FX.ShellPulseAmount)

	local whistle = shell.whistle
	local billboard = if whistle then whistle.Parent :: BillboardGui? else nil
	if not whistle or not billboard then
		return
	end
	local remaining = shell.flight - elapsed
	local show = heading.Y < 0 and remaining < FX.WhistleSeconds
	billboard.Enabled = show
	if show then
		local closeness = 1 - remaining / FX.WhistleSeconds
		whistle.TextSize = math.floor(FX.WhistleTextMin + (FX.WhistleTextMax - FX.WhistleTextMin) * closeness)
	end
end

local function updateShells()
	local now = os.clock()
	local stepSeconds = ArenaConfig.SimStep * ArenaConfig.SampleEvery
	for index = #shells, 1, -1 do
		local shell = shells[index]
		local elapsed = now - shell.start
		if elapsed >= shell.flight or not shell.tracer.Parent then
			finishShell(shell)
			table.remove(shells, index)
		else
			moveShell(shell, elapsed, stepSeconds)
		end
	end
end

local function updateStreaks(dt: number)
	if streaksShown == 0 then
		return
	end
	local half = FX.WindStreakSpan / 2
	local center = Terrain.Width() / 2
	for index = 1, streaksShown do
		local streak = streaks[index]
		streak.x += wind * FX.WindStreakSpeed * streak.speedMul * dt
		if streak.x > center + half then
			streak.x -= FX.WindStreakSpan
		elseif streak.x < center - half then
			streak.x += FX.WindStreakSpan
		end
		local position = streak.part.Position
		streak.part.Position = Vector3.new(origin.X + streak.x, position.Y, position.Z)
	end
end

local function updateGhosts(dt: number)
	ghostClock += dt
	if ghostClock < GHOST_STEP then
		return
	end
	ghostClock = 0
	local now = os.clock()
	for userId, ghost in ghosts do
		local fraction = (now - ghost.born) / FX.GhostSeconds
		if fraction >= 1 then
			ghost.folder:Destroy()
			ghosts[userId] = nil
		else
			local transparency = FX.GhostStartTransparency + (1 - FX.GhostStartTransparency) * fraction
			for _, dash in ghost.folder:GetChildren() do
				(dash :: Part).Transparency = transparency
			end
		end
	end
end

local function clear()
	janitor:Cleanup()
	stopShake()
	folder = nil
	flashFrame = nil
	inArena = false
	wind = 0
	streaksShown = 0
	slowUntil = 0
	lastShooter = 0
	table.clear(shells)
	table.clear(bits)
	table.clear(ghosts)
	table.clear(streaks)
	table.clear(scorches)
	table.clear(tankSpots)
	table.clear(heights)
	lastStyle = FX.Weapons[FX.DefaultWeapon]
	grassColor = FX.DebrisColors[#FX.DebrisColors]
end

local function rememberTank(row: any)
	if type(row) ~= "table" or type(row.userId) ~= "number" or type(row.x) ~= "number" or type(row.y) ~= "number" then
		return
	end
	local previous = tankSpots[row.userId]
	local alive = if type(row.alive) == "boolean" then row.alive else previous == nil or previous.alive
	if type(row.health) == "number" and row.health <= 0 then
		alive = false
	end
	tankSpots[row.userId] = { x = row.x, y = row.y, alive = alive }
end

local function build(data: { [string]: any })
	clear()
	local heightsData, originData, tankData = data.heights, data.origin, data.tanks
	if type(heightsData) ~= "table" or typeof(originData) ~= "Vector3" or type(tankData) ~= "table" then
		return
	end
	local participant = false
	for _, row in tankData do
		if type(row) == "table" and row.userId == player.UserId then
			participant = true
		end
	end
	if not participant then
		return
	end

	origin = originData
	heights = table.clone(heightsData)
	for _, row in tankData do
		rememberTank(row)
	end
	if type(data.wind) == "number" then
		wind = data.wind
	end
	if type(data.seed) == "number" then
		local themes = SceneryConfig.Themes
		grassColor = themes[math.floor(data.seed) % #themes + 1].tuft
	end

	local container = Instance.new("Folder")
	container.Name = "ArenaFx"
	container.Parent = Workspace
	janitor:Add(container, "Destroy")
	folder = container
	inArena = true
	buildStreaks(container)
	buildFlash()
end

local function onShot(data: any)
	if not inArena or type(data) ~= "table" or type(data.userId) ~= "number" or type(data.flightSeconds) ~= "number" then
		return
	end
	local samples = readSamples(data.samples)
	if not samples then
		return
	end
	local style = styleOf(data.weaponId)
	lastStyle = style
	lastShooter = data.userId
	muzzleFx(data.userId, samples, data.angle, style)
	startShell(data.userId, samples, data.flightSeconds, style)
end

local function readHits(hits: any, x: number, y: number): ({ HitRow }, { [number]: boolean }, boolean)
	local rows: { HitRow } = {}
	local hitIds: { [number]: boolean } = {}
	local direct = false
	if type(hits) ~= "table" then
		return rows, hitIds, direct
	end
	for _, hit in hits do
		local spot = if type(hit) == "table" and type(hit.userId) == "number" then tankSpots[hit.userId] else nil
		if spot and type(hit.damage) == "number" then
			local lethal = type(hit.health) == "number" and hit.health <= 0
			table.insert(rows, { userId = hit.userId, spot = spot, damage = hit.damage, lethal = lethal })
			hitIds[hit.userId] = true
			local dx, dy = spot.x - x, spot.y + HULL_LIFT - y
			direct = direct or math.sqrt(dx * dx + dy * dy) <= FX.DirectHitStuds
		end
	end
	return rows, hitIds, direct
end

local function closeCalls(x: number, y: number, radius: number, hitIds: { [number]: boolean }): { TankSpot }
	local list = {}
	for userId, spot in tankSpots do
		local dx, dy = spot.x - x, spot.y + HULL_LIFT - y
		if spot.alive and not hitIds[userId] and math.sqrt(dx * dx + dy * dy) <= radius + FX.CloseStuds then
			table.insert(list, spot)
		end
	end
	return list
end

local function onBlast(data: any)
	if not inArena or type(data) ~= "table" then
		return
	end
	local x, y, radius = data.x, data.y, data.radius
	if type(x) ~= "number" or type(y) ~= "number" or type(radius) ~= "number" then
		return
	end

	local rows, hitIds, direct = readHits(data.hits, x, y)
	local closeSpots = closeCalls(x, y, radius, hitIds)

	local first, last, slice = data.first, data.last, data.slice
	if type(first) == "number" and type(last) == "number" and type(slice) == "table" then
		clearScorch(first, last)
		for offset, height in slice do
			if type(height) == "number" then
				heights[first + offset - 1] = height
			end
		end
	end

	if type(data.tanks) == "table" then
		for _, row in data.tanks do
			rememberTank(row)
		end
	end

	local killed, big = false, direct
	for _, row in rows do
		killed = killed or row.lethal
		big = big or row.damage >= FX.DamageBig
	end
	local hitstop = if killed then FX.KillHitstopSeconds elseif big then FX.HitstopSeconds else 0
	if hitstop > 0 then
		slowUntil = os.clock() + hitstop + FX.SlowMoSeconds
	end

	local crater = if type(data.crater) == "number" then data.crater else radius
	blastFx(x, y, radius, crater, lastStyle, hitstop)
	scorch(x, crater)
	addShake(radius * FX.ShakePerRadius * (if hitstop > 0 then FX.ShakeBigBonus else 1))

	if hitstop > 0 then
		task.delay(hitstop, hitFeedback, x, y, rows, closeSpots, direct)
	else
		hitFeedback(x, y, rows, closeSpots, direct)
	end
end

function ProjectileFxController:Init() end

function ProjectileFxController:Start()
	ArenaState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			build(data)
		end
	end)
	ShotFired.OnClientEvent:Connect(onShot)
	BlastResolved.OnClientEvent:Connect(onBlast)
	TankUpdate.OnClientEvent:Connect(rememberTank)

	TurnState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.wind) ~= "number" or not inArena then
			return
		end
		wind = data.wind
		updateStreakSizes()
	end)

	RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.phase == "Lobby" and inArena then
			clear()
		end
	end)

	RunService.Heartbeat:Connect(function(dt: number)
		if not inArena then
			return
		end
		updateShells()
		updateBits(dt)
		updateStreaks(dt)
		updateGhosts(dt)
	end)
end

return ProjectileFxController
