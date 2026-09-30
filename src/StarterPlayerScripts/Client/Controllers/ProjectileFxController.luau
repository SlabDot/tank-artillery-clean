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
local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local SHAKE_BIND = "ArenaFxShake"
local GHOST_STEP = 0.1
local FADE_SECONDS = 0.35

type Style = { color: Color3, size: number, trailWidth: number, smoke: Color3 }
type Shell = {
	tracer: Part,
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

local ProjectileFxController = {}

local player = Players.LocalPlayer
local janitor = Janitor.new()
local rng = Random.new()
local folder: Folder? = nil
local origin = Vector3.zero
local heights: Terrain.Heights = {}
local tankSpots: { [number]: { x: number, y: number } } = {}
local inArena = false
local wind = 0
local shells: { Shell } = {}
local bits: { Bit } = {}
local ghosts: { [number]: Ghost } = {}
local streaks: { Streak } = {}
local streaksShown = 0
local ghostClock = 0
local shake = { amplitude = 0, startedAt = 0 }
local shakeBound = false
local lastStyle: Style = FX.Weapons[FX.DefaultWeapon]

local function world(x: number, y: number, z: number): Vector3
	return origin + Vector3.new(x, y, z)
end

local function styleOf(weaponId: any): Style
	local key = if type(weaponId) == "string" and FX.Weapons[weaponId] then weaponId else FX.DefaultWeapon
	return FX.Weapons[key]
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
	local container = folder
	if not container then
		return
	end
	local anchor = makePart(Vector3.one * 0.2, Color3.new(1, 1, 1), container)
	anchor.Transparency = 1
	anchor.CFrame = if direction then CFrame.lookAt(position, position + direction) else CFrame.new(position)

	local emitter = Instance.new("ParticleEmitter")
	emitter.Rate = 0
	emitter.EmissionDirection = Enum.NormalId.Front
	emitter.Texture = SMOKE_TEXTURE
	for name, value in properties do
		(emitter :: any)[name] = value
	end
	emitter.Parent = anchor
	emitter:Emit(count)
	Debris:AddItem(anchor, lifetime + 0.5)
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
end

local function stepShake()
	local camera = Workspace.CurrentCamera
	local elapsed = os.clock() - shake.startedAt
	if not camera or elapsed >= FX.ShakeSeconds then
		stopShake()
		return
	end
	local falloff = (1 - elapsed / FX.ShakeSeconds) ^ 2
	local phase = elapsed * FX.ShakeFrequency
	local amount = shake.amplitude * falloff
	local offset = Vector3.new(math.noise(phase, 1.7) * 2 * amount, math.noise(phase, 8.3) * 2 * amount, 0)
	camera.CFrame = camera.CFrame * CFrame.new(offset)
end

local function addShake(amplitude: number)
	amplitude = math.min(amplitude, FX.ShakeMax)
	local elapsed = os.clock() - shake.startedAt
	local remaining = if shakeBound then shake.amplitude * (1 - elapsed / FX.ShakeSeconds) else 0
	shake.amplitude = math.max(amplitude, remaining)
	shake.startedAt = os.clock()
	if not shakeBound then
		shakeBound = true
		RunService:BindToRenderStep(SHAKE_BIND, Enum.RenderPriority.Last.Value, stepShake)
	end
end

local function muzzleFx(samples: { { number } }, angle: any, style: Style)
	local container = folder
	if not container then
		return
	end
	local position = samplePosition(samples, 1)
	local direction = if type(angle) == "number"
		then Vector3.new(math.cos(math.rad(angle)), math.sin(math.rad(angle)), 0)
		else (samplePosition(samples, 2) - position).Unit

	local flash = makePart(Vector3.one * 0.6, Color3.fromRGB(255, 240, 200):Lerp(style.color, 0.3), container)
	flash.Shape = Enum.PartType.Ball
	flash.Material = Enum.Material.Neon
	flash.Position = position
	TweenService:Create(
		flash,
		TweenInfo.new(FX.MuzzleFlashSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.one * FX.MuzzleFlashSize * style.size / 1.3, Transparency = 1 }
	):Play()
	Debris:AddItem(flash, FX.MuzzleFlashSeconds + 0.1)

	for _ = 1, FX.MuzzleSparks do
		local spread = Vector3.new(rng:NextNumber(-0.5, 0.5), rng:NextNumber(-0.5, 0.5), rng:NextNumber(-0.3, 0.3))
		spawnBit(
			position,
			(direction + spread).Unit * rng:NextNumber(14, 34),
			Vector3.new(0.35, 0.35, 0.35),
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
end

local function startShell(userId: number, samples: { { number } }, flight: number, style: Style)
	local container = folder
	if not container then
		return
	end
	local tracer = makePart(Vector3.one * style.size, style.color, container)
	tracer.Shape = Enum.PartType.Ball
	tracer.Material = Enum.Material.Neon
	tracer.Position = samplePosition(samples, 1)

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
	trail.Color = ColorSequence.new(style.color, style.color:Lerp(style.smoke, 0.7))
	trail.Transparency = fadeSequence(0.1, 1)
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

	table.insert(shells, {
		tracer = tracer,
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
	for _, emitter in shell.emitters do
		emitter.Enabled = false
	end
	Debris:AddItem(shell.tracer, FX.TrailLifetime + 1)
	drawGhost(shell.userId, shell.samples, shell.style)
end

local function popNumber(position: Vector3, damage: number, lethal: boolean)
	local container = folder
	if not container then
		return
	end
	local anchor = makePart(Vector3.one * 0.2, Color3.new(1, 1, 1), container)
	anchor.Transparency = 1
	anchor.Position = position

	local weight = math.clamp(damage / FX.DamageBig, 0, 1)
	local color = if damage >= FX.DamageBig
		then Color3.fromRGB(255, 70, 60)
		elseif damage >= FX.DamageSmall then Color3.fromRGB(255, 150, 60)
		else Color3.fromRGB(255, 226, 110)

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(200, 70)
	billboard.AlwaysOnTop = true
	billboard.Adornee = anchor
	billboard.Parent = anchor

	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.GothamBlack
	text.TextSize = math.floor(22 + (FX.DamageMaxTextSize - 22) * weight)
	text.TextColor3 = color
	text.TextStrokeTransparency = 0
	text.TextStrokeColor3 = Color3.fromRGB(30, 20, 20)
	text.Text = if lethal then `-{damage} KO` else `-{damage}`
	text.Parent = billboard

	local scale = Instance.new("UIScale")
	scale.Scale = 0.4
	scale.Parent = text

	TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	TweenService:Create(
		anchor,
		TweenInfo.new(FX.DamageSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Position = position + Vector3.new(0, FX.DamageRiseStuds, 0) }
	):Play()
	TweenService:Create(
		text,
		TweenInfo.new(FX.DamageSeconds * 0.4, Enum.EasingStyle.Linear, Enum.EasingDirection.In, 0, false, FX.DamageSeconds * 0.6),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }
	):Play()
	Debris:AddItem(anchor, FX.DamageSeconds + 0.3)
end

local function ringFx(position: Vector3, radius: number, color: Color3)
	local container = folder
	if not container then
		return
	end
	local anchor = makePart(Vector3.one * 0.2, Color3.new(1, 1, 1), container)
	anchor.Transparency = 1
	anchor.Position = position

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromScale(radius * 0.4, radius * 0.4)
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
	stroke.Color = color:Lerp(Color3.new(1, 1, 1), 0.5)
	stroke.Thickness = FX.RingStroke
	stroke.Parent = frame

	local info = TweenInfo.new(FX.RingSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(billboard, info, { Size = UDim2.fromScale(radius * 3.6, radius * 3.6) }):Play()
	TweenService:Create(stroke, info, { Transparency = 1, Thickness = 1 }):Play()
	Debris:AddItem(anchor, FX.RingSeconds + 0.2)
end

local function blastFx(x: number, y: number, radius: number, crater: number, style: Style)
	local container = folder
	if not container then
		return
	end
	local position = world(x, y, 0)

	local fireball = makePart(Vector3.one * radius * 0.4, style.color, container)
	fireball.Shape = Enum.PartType.Ball
	fireball.Material = Enum.Material.Neon
	fireball.Transparency = 0.15
	fireball.Position = position
	TweenService:Create(
		fireball,
		TweenInfo.new(FX.FireballSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.one * radius * 2.1, Transparency = 1 }
	):Play()
	Debris:AddItem(fireball, FX.FireballSeconds + 0.1)

	local core = makePart(Vector3.one * radius * 0.3, Color3.fromRGB(255, 250, 230), container)
	core.Shape = Enum.PartType.Ball
	core.Material = Enum.Material.Neon
	core.Position = position
	TweenService:Create(
		core,
		TweenInfo.new(FX.FireballSeconds * 0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.one * radius * 1.2, Transparency = 1 }
	):Play()
	Debris:AddItem(core, FX.FireballSeconds)

	ringFx(position, radius, style.color)

	local count = math.min(FX.DebrisMax, math.floor(crater * FX.DebrisPerRadius))
	for _ = 1, count do
		local theta = math.rad(rng:NextNumber(15, 165))
		local speed = rng:NextNumber(FX.DebrisSpeedMin, FX.DebrisSpeedMax) * (0.7 + radius / 40)
		local size = rng:NextNumber(FX.DebrisSizeMin, FX.DebrisSizeMax)
		local start = position + Vector3.new(rng:NextNumber(-0.5, 0.5) * crater, rng:NextNumber(-0.3, 0.3) * crater, rng:NextNumber(-1, 2))
		spawnBit(
			start,
			Vector3.new(math.cos(theta) * speed, math.sin(theta) * speed, rng:NextNumber(-3, 3)),
			Vector3.new(size, size * rng:NextNumber(0.6, 1), size),
			FX.DebrisColors[rng:NextInteger(1, #FX.DebrisColors)],
			FX.DebrisLife * rng:NextNumber(0.8, 1.2),
			FX.DebrisGravity,
			false,
			true
		)
	end

	local scale = radius / 12
	burst(position, FX.DustPuff, {
		Color = ColorSequence.new(FX.DebrisColors[1]:Lerp(Color3.new(1, 1, 1), 0.2)),
		Size = sizeSequence(2 * scale, 7 * scale),
		Transparency = fadeSequence(0.3, 1),
		Lifetime = NumberRange.new(0.6, 1.3),
		Speed = NumberRange.new(10, 26),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 3,
	}, 1.3)
	burst(position, FX.BlastSmoke, {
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

	addShake(radius * FX.ShakePerRadius)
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

local function updateBits(dt: number)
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
			shell.tracer.Position = samplePosition(shell.samples, elapsed / stepSeconds + 1)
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
	inArena = false
	wind = 0
	streaksShown = 0
	table.clear(shells)
	table.clear(bits)
	table.clear(ghosts)
	table.clear(streaks)
	table.clear(tankSpots)
	table.clear(heights)
	lastStyle = FX.Weapons[FX.DefaultWeapon]
end

local function rememberTank(row: any)
	if type(row) == "table" and type(row.userId) == "number" and type(row.x) == "number" and type(row.y) == "number" then
		tankSpots[row.userId] = { x = row.x, y = row.y }
	end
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

	local container = Instance.new("Folder")
	container.Name = "ArenaFx"
	container.Parent = Workspace
	janitor:Add(container, "Destroy")
	folder = container
	inArena = true
	buildStreaks(container)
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
	muzzleFx(samples, data.angle, style)
	startShell(data.userId, samples, data.flightSeconds, style)
end

local function onBlast(data: any)
	if not inArena or type(data) ~= "table" then
		return
	end
	if type(data.x) ~= "number" or type(data.y) ~= "number" or type(data.radius) ~= "number" then
		return
	end
	local first, last, slice = data.first, data.last, data.slice
	if type(first) == "number" and type(last) == "number" and type(slice) == "table" then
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

	local crater = if type(data.crater) == "number" then data.crater else data.radius
	blastFx(data.x, data.y, data.radius, crater, lastStyle)

	if type(data.hits) ~= "table" then
		return
	end
	for _, hit in data.hits do
		local spot = if type(hit) == "table" and type(hit.userId) == "number" then tankSpots[hit.userId] else nil
		if spot and type(hit.damage) == "number" then
			local lethal = type(hit.health) == "number" and hit.health <= 0
			popNumber(world(spot.x, spot.y + 8, 2), hit.damage, lethal)
		end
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
