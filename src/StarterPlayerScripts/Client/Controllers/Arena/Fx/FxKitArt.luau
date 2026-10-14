--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")
local ArenaScale = require("./ArenaScale")
local FxArena = require("./FxArena")
local FxBits = require("./FxBits")
local FxBursts = require("./FxBursts")
local FxDraw = require("./FxDraw")
local FxKitTypes = require("./FxKitTypes")
local SceneryParts = require("./SceneryParts")

export type Streak = {
	color: Color3,
	width: number,
	lifetime: number,
	-- Sideways wiggle in studs and its speed in radians per second, for a scribbled line.
	wobble: number?,
	wobbleSpeed: number?,
}

local WHITE = Color3.new(1, 1, 1)
local THIN = 0.3
local TOE_ANGLES = { 40, 75, 105, 140 }
local BACK = Enum.EasingStyle.Back
local QUAD = Enum.EasingStyle.Quad
local OUT = Enum.EasingDirection.Out
local IN = Enum.EasingDirection.In
local NEAR_TANK = 6

-- Shared drawing for the Fx/Weapons kits; it is not a weapon, so no weapon id ever looks it up as a kit.
local FxKitArt = {}

function FxKitArt.Piece(
	name: string,
	size: Vector3,
	color: Color3,
	cframe: CFrame,
	seconds: number,
	look: SceneryParts.Look?
): Part?
	local folder = FxDraw.Folder()
	if not folder then
		return nil
	end
	local part = SceneryParts.Part(name, size, color, cframe, folder, look)
	task.delay(seconds + 0.1, part.Destroy, part)
	return part
end

-- A small flying body built in code: the first part is the model's primary part.
function FxKitArt.Body(name: string, build: (model: Model) -> BasePart): Model
	local model = Instance.new("Model")
	model.Name = name
	model.PrimaryPart = build(model)
	return model
end

function FxKitArt.Combine(first: FxKitTypes.Rider?, second: FxKitTypes.Rider?): FxKitTypes.Rider?
	if not first or not second then
		return first or second
	end
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			for _, rider in { first, second } do
				if rider.Step then
					rider.Step(elapsed, position, body)
				end
			end
		end,
		Finish = function(position: Vector3)
			for _, rider in { first, second } do
				if rider.Finish then
					rider.Finish(position)
				end
			end
		end,
	}
end

-- A trail drawn by the kit itself, for shells whose authored trail is the wrong colour or width.
function FxKitArt.Streak(options: Streak): FxKitTypes.Rider
	local carrier: Part? = nil
	local last: Vector3? = nil
	local function make(position: Vector3): Part?
		local folder = FxDraw.Folder()
		if not folder then
			return nil
		end
		local part = SceneryParts.Part("Streak", Vector3.one * 0.1, options.color, CFrame.new(position), folder, {
			transparency = 1,
		})
		local top = Instance.new("Attachment")
		top.Position = ArenaScale.Vector(Vector3.new(0, options.width / 2, 0))
		top.Parent = part
		local bottom = Instance.new("Attachment")
		bottom.Position = ArenaScale.Vector(Vector3.new(0, -options.width / 2, 0))
		bottom.Parent = part
		local trail = Instance.new("Trail")
		trail.Attachment0 = top
		trail.Attachment1 = bottom
		trail.Lifetime = options.lifetime
		trail.LightEmission = 0.3
		trail.FaceCamera = true
		trail.MinLength = ArenaScale.Studs(0.05)
		trail.Color = ColorSequence.new(options.color:Lerp(WHITE, 0.25), options.color)
		trail.Transparency = FxArena.Fade(0.05, 1)
		trail.WidthScale = FxArena.Fade(1, 0.3)
		trail.Parent = part
		return part
	end
	return {
		Step = function(elapsed: number, position: Vector3)
			local part = carrier or make(position)
			carrier = part
			if not part then
				return
			end
			local offset = Vector3.zero
			local previous = last
			if options.wobble and previous and (position - previous).Magnitude > 1e-3 then
				local heading = (position - previous).Unit
				local side = Vector3.new(-heading.Y, heading.X, 0)
				offset = side * options.wobble * math.sin(elapsed * (options.wobbleSpeed or 20))
			end
			last = position
			part.CFrame = CFrame.new(ArenaScale.Out(position + offset))
		end,
		Finish = function()
			local part = carrier
			if part then
				task.delay(options.lifetime + 0.2, part.Destroy, part)
			end
		end,
	}
end

-- Little glowing bits shed behind a shell every `every` seconds.
function FxKitArt.Sparks(colors: { Color3 }, every: number, speed: number, size: number): FxKitTypes.Rider
	local nextAt = 0
	return {
		Step = function(elapsed: number, position: Vector3)
			if elapsed < nextAt then
				return
			end
			nextAt = elapsed + every
			local rng = FxArena.rng
			FxBits.Spawn({
				position = position,
				velocity = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), 0) * speed,
				size = Vector3.one * size * rng:NextNumber(0.7, 1.2),
				color = FxArena.Pick(colors),
				life = rng:NextNumber(0.25, 0.45),
				gravity = 10,
				neon = true,
				grounded = false,
			})
		end,
	}
end

-- Runs `drop` every `every` seconds of flight, at the shell's position.
function FxKitArt.Every(every: number, drop: (position: Vector3) -> ()): FxKitTypes.Rider
	local nextAt = every
	return {
		Step = function(elapsed: number, position: Vector3)
			if elapsed >= nextAt then
				nextAt = elapsed + every
				drop(position)
			end
		end,
	}
end

function FxKitArt.Puff(position: Vector3, count: number, color: Color3, scale: number)
	FxBursts.Emit(position, count, {
		color = ColorSequence.new(color, color:Lerp(WHITE, 0.35)),
		size = FxArena.Fade(1.5 * scale, 4 * scale),
		transparency = FxArena.Fade(0.35, 1),
		lifetime = NumberRange.new(0.6, 1.1),
		speed = NumberRange.new(2, 6),
		spread = Vector2.new(70, 70),
		acceleration = Vector3.new(FxArena.wind * 0.3, 3, 0),
		drag = 2,
		rotation = NumberRange.new(0, 360),
		rotSpeed = NumberRange.new(-30, 30),
	}, Vector3.yAxis)
end

local function round(part: Part?)
	if part then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = part
	end
end

local function pop(part: Part?, full: Vector3, seconds: number)
	if not part then
		return
	end
	FxArena.Tween(part, seconds * 0.35, { Size = full }, BACK, OUT)
	FxArena.Tween(part, seconds * 0.65, { Transparency = 1 }, QUAD, IN, seconds * 0.35)
end

-- A flat paw print facing the camera that pops up and fades: a pad and four toes above it.
function FxKitArt.Paw(position: Vector3, color: Color3, size: number, seconds: number, neon: boolean)
	local material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	local center = position
	local padSize = Vector3.new(size * 1.1, size * 0.9, THIN)
	local pad = FxKitArt.Piece("Paw", padSize * 0.3, color, CFrame.new(center), seconds, { material = material })
	round(pad)
	pop(pad, padSize, seconds)
	for _, degrees in TOE_ANGLES do
		local theta = math.rad(degrees)
		local spot = center + Vector3.new(math.cos(theta), math.sin(theta), 0) * size * 0.85
		local toeSize = Vector3.new(size * 0.42, size * 0.48, THIN)
		local toe = FxKitArt.Piece("Toe", toeSize * 0.3, color, CFrame.new(spot), seconds, { material = material })
		round(toe)
		pop(toe, toeSize, seconds)
	end
end

-- Chunky two-square stars flung outward from a point, spinning as they fade.
function FxKitArt.Stars(position: Vector3, count: number, colors: { Color3 }, size: number, reach: number, seconds: number)
	local rng = FxArena.rng
	local center = position
	local shown = FxArena.Count(count)
	for index = 1, shown do
		local theta = math.pi * 2 * (index - 1) / shown + rng:NextNumber(-0.3, 0.3)
		local target = center + Vector3.new(math.cos(theta), math.sin(theta), 0) * reach * rng:NextNumber(0.7, 1)
		local color = FxArena.Pick(colors)
		local spin = rng:NextNumber(-3, 3)
		for _, turn in { 0, math.pi / 4 } do
			local start = CFrame.new(center) * CFrame.Angles(0, 0, turn)
			local piece = FxDraw.Neon("Star", Vector3.new(size, size, THIN), color, start, seconds)
			if piece then
				local goal = {
					CFrame = CFrame.new(target) * CFrame.Angles(0, 0, turn + spin),
					Size = Vector3.new(size, size, THIN) * 0.5,
					Transparency = 1,
				}
				FxArena.Tween(piece, seconds, goal, QUAD, OUT)
			end
		end
	end
end

function FxKitArt.Smoke(position: Vector3, count: number, color: Color3, scale: number)
	FxBursts.Emit(position, count, {
		color = ColorSequence.new(color, color:Lerp(WHITE, 0.2)),
		size = FxArena.Fade(2 * scale, 6 * scale),
		transparency = FxArena.Fade(0.3, 1),
		lifetime = NumberRange.new(0.9, 1.6),
		speed = NumberRange.new(3, 8),
		spread = Vector2.new(50, 50),
		acceleration = Vector3.new(FxArena.wind * 0.5, 4, 0),
		drag = 1.5,
		rotation = NumberRange.new(0, 360),
		rotSpeed = NumberRange.new(-25, 25),
	}, Vector3.yAxis)
end

-- A copy of an authored Assets/WeaponModels model in the arena (a plane on its run, a satellite overhead),
-- scaled so its longest side is `studs`, with only the parts of `level` and below, drawn (ArenaScale). Gone after
-- `seconds`.
function FxKitArt.Prop(name: string, studs: number, level: number?, seconds: number): Model?
	local folder = FxDraw.Folder()
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local models = assets and assets:FindFirstChild("WeaponModels")
	local source = models and models:FindFirstChild(name)
	if not folder or not source or not source:IsA("Model") then
		return nil
	end
	local model = source:Clone()
	if level then
		WeaponLevel.ShowParts(model, level)
	end
	local extents = model:GetExtentsSize()
	model:ScaleTo(studs / math.max(extents.X, extents.Y, extents.Z, 0.1))
	ArenaScale.Fit(model)
	model.Parent = folder
	task.delay(FxArena.Real(seconds) + 0.1, model.Destroy, model)
	return model
end

-- A glowing ball that billows from `from` to `to`, growing, cooling to `cooled` and fading over `seconds`.
function FxKitArt.Billow(from: Vector3, to: Vector3, sizes: Vector2, hot: Color3, cooled: Color3, seconds: number)
	local folder = FxDraw.Folder()
	if not folder then
		return
	end
	local look = { material = Enum.Material.Neon }
	local ball = SceneryParts.Ball("Billow", sizes.X, hot, from, folder, look)
	FxArena.Tween(ball, seconds * 0.45, { Position = to, Size = Vector3.one * sizes.Y }, QUAD, OUT)
	FxArena.Tween(ball, seconds * 0.45, { Color = cooled }, QUAD, IN, seconds * 0.2)
	FxArena.Tween(ball, seconds * 0.45, { Transparency = 1 }, QUAD, IN, seconds * 0.55)
	task.delay(seconds + 0.1, ball.Destroy, ball)
end

function FxKitArt.FadeModel(model: Model, seconds: number)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			FxArena.Tween(part, seconds, { Transparency = 1 })
		end
	end
end

-- Moves a model along full-size `path(t)` (t from 0 to 1 over `seconds` of shot time), every frame until done or gone.
function FxKitArt.Fly(model: Model, seconds: number, path: (t: number) -> CFrame)
	local start = FxArena.Clock()
	local connection: RBXScriptConnection? = nil
	connection = RunService.Heartbeat:Connect(function()
		local t = (FxArena.Clock() - start) / seconds
		if not model.Parent or t >= 1 then
			if model.Parent then
				model:PivotTo(ArenaScale.OutFrame(path(1)))
			end
			(connection :: RBXScriptConnection):Disconnect()
			return
		end
		model:PivotTo(ArenaScale.OutFrame(path(t)))
	end)
	model:PivotTo(ArenaScale.OutFrame(path(0)))
end

-- Seconds a dropped shell takes to fall `height` studs, as the server simulates it (WeaponConfig.DropSpeed start).
function FxKitArt.FallSeconds(height: number): number
	local speed, gravity = WeaponConfig.DropSpeed, ArenaConfig.Gravity
	return (-speed + math.sqrt(speed * speed + 2 * gravity * height)) / gravity
end

-- Which sample a shell is drawing `elapsed` seconds into its flight.
function FxKitArt.SampleAt(elapsed: number): number
	return elapsed / Ballistics.SampleSeconds + 1
end

-- Whether a flight ended against a tank rather than in the ground or the sky.
function FxKitArt.EndedOnTank(samples: { { number } }): boolean
	local last = samples[#samples]
	for userId, spot in FxArena.tankSpots do
		local hull = FxDraw.Hull(userId)
		if spot.alive and hull and (hull - FxDraw.At(last[1], last[2])).Magnitude <= NEAR_TANK then
			return true
		end
	end
	return false
end

-- Whether a flight stopped in mid-air (an apex split) rather than on the ground.
function FxKitArt.EndedInAir(samples: { { number } }): boolean
	local last = samples[#samples]
	return last[2] > Terrain.HeightAt(FxArena.heights, last[1]) + 2 and not FxKitArt.EndedOnTank(samples)
end

return FxKitArt
