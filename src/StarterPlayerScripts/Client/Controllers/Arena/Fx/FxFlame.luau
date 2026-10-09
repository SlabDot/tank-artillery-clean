--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local FxArena = require(script.Parent.FxArena)
local FxBits = require(script.Parent.FxBits)
local FxBlasts = require(script.Parent.FxBlasts)
local FxBursts = require(script.Parent.FxBursts)
local FxScorches = require(script.Parent.FxScorches)
local FxVfx = require(script.Parent.FxVfx)
local SceneryParts = require(script.Parent.SceneryParts)

local FLAME = SceneryConfig.Fx.Flame
local WHITE = Color3.new(1, 1, 1)
local SMOKE_SPIN = NumberRange.new(-40, 40)
local QUAD = Enum.EasingStyle.Quad
local SINE = Enum.EasingStyle.Sine
local IN = Enum.EasingDirection.In
local OUT = Enum.EasingDirection.Out

type Ray = { x: number, y: number, direction: Vector3, length: number, grounded: boolean }

local FxFlame = {}

local parent: Folder? = nil

local function number(value: any): number?
	return if type(value) == "number" and value == value then value else nil
end

local function bearingOf(angle: number, half: number, index: number, count: number): number
	return angle - half + 2 * half * (index - 1) / math.max(1, count - 1)
end

-- The server sends where each ray of fire stopped; rays are spread evenly across the cone in order.
local function readRays(cone: { [string]: any }, x: number, y: number, angle: number, half: number): { Ray }
	local rays: { Ray } = {}
	local list = if type(cone.rays) == "table" then cone.rays else {}
	for index, row in list do
		local endX = if type(row) == "table" then number(row[1]) else nil
		local endY = if type(row) == "table" then number(row[2]) else nil
		if endX and endY then
			local radians = math.rad(bearingOf(angle, half, index, #list))
			table.insert(rays, {
				x = endX,
				y = endY,
				direction = Vector3.new(math.cos(radians), math.sin(radians), 0),
				length = math.sqrt((endX - x) ^ 2 + (endY - y) ^ 2),
				grounded = row[3] == 1,
			})
		end
	end
	return rays
end

local function hotColor(): Color3
	return if FxArena.rng:NextNumber() < 0.5 then FxArena.Pick(FLAME.Hot) else FxArena.Pick(FLAME.Mid)
end

local function later(delay: number, run: () -> ())
	task.delay(delay, function()
		if FxArena.active then
			run()
		end
	end)
end

local function jet(origin: Vector3, angle: number, length: number, width: number, color: Color3, glow: boolean)
	local container = parent
	if not container or length <= 0 then
		return
	end
	local start = CFrame.new(origin) * CFrame.Angles(0, 0, math.rad(angle))
	local part = SceneryParts.Part("FlameJet", Vector3.new(0.2, width * 0.4, width * 0.4), color, start, container, {
		material = Enum.Material.Neon,
		shape = Enum.PartType.Cylinder,
		transparency = 0.15,
	})
	local full = { Size = Vector3.new(length, width, width), CFrame = start * CFrame.new(length / 2, 0, 0) }
	FxArena.Tween(part, FLAME.GushSeconds, full, QUAD, OUT)
	local fade = FLAME.Seconds - FLAME.GushSeconds
	task.delay(FLAME.GushSeconds, function()
		if part.Parent then
			local goal = { Size = Vector3.new(length, width * 0.3, width * 0.3), Transparency = 1 }
			FxArena.Tween(part, fade, goal, QUAD, IN)
		end
	end)
	if glow and not FxArena.quality.low then
		local light = Instance.new("PointLight")
		light.Color = FLAME.Mid[1]
		light.Range = FLAME.LightRange
		light.Brightness = FLAME.LightBrightness
		light.Parent = part
		FxArena.Tween(light, FLAME.Seconds, { Brightness = 0 }, QUAD, IN)
	end
	task.delay(FLAME.Seconds + 0.1, part.Destroy, part)
end

local function lick(origin: Vector3, ray: Ray)
	local rng = FxArena.rng
	local reach = ray.length * rng:NextNumber(0.65, 1)
	if reach < 0.5 then
		return
	end
	local seconds = FLAME.LickSeconds * rng:NextNumber(0.8, 1.2)
	local width = FLAME.LickStart + reach * FLAME.LickGrow
	local ball = FxBlasts.GlowBall(origin, FLAME.LickStart, hotColor(), seconds + 0.1)
	if not ball then
		return
	end
	ball.Transparency = 0.05
	local sway = Vector3.new(0, rng:NextNumber(-0.2, 0.2) * width, 0)
	local goal = { Position = origin + ray.direction * reach + sway, Size = Vector3.one * width }
	FxArena.Tween(ball, seconds, goal, QUAD, OUT)
	FxArena.Tween(ball, seconds, { Color = FxArena.Pick(FLAME.Cool), Transparency = 1 }, QUAD, IN)
end

-- Fire that hit the ground spreads a little and licks up off the surface it scorched.
local function groundLick(x: number)
	local rng = FxArena.rng
	local surface = Terrain.HeightAt(FxArena.heights, x)
	local base = FxArena.World(x, surface, 0)
	local seconds = FLAME.LickSeconds * rng:NextNumber(0.9, 1.4)
	local ball = FxBlasts.GlowBall(base, 0.8, hotColor(), seconds + 0.1)
	if not ball then
		return
	end
	ball.Transparency = 0.1
	local rise = Vector3.new(FxArena.wind * 0.2, FLAME.GroundLickHeight * rng:NextNumber(0.6, 1.2), 0)
	local goal = { Position = base + rise, Size = Vector3.one * rng:NextNumber(2, 3.5) }
	FxArena.Tween(ball, seconds, goal, SINE, OUT)
	FxArena.Tween(ball, seconds, { Color = FxArena.Pick(FLAME.Cool), Transparency = 1 }, QUAD, IN)
end

local function embers(origin: Vector3, rays: { Ray })
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(FLAME.Embers) do
		local ray = FxArena.Pick(rays)
		FxBits.Spawn({
			position = origin + ray.direction * ray.length * rng:NextNumber(0.2, 0.9),
			velocity = ray.direction * rng:NextNumber(8, 26) + Vector3.new(0, rng:NextNumber(4, 14), 0),
			size = Vector3.one * rng:NextNumber(0.2, 0.4),
			color = hotColor(),
			life = rng:NextNumber(0.5, 1),
			gravity = 20,
			neon = true,
			grounded = false,
		})
	end
end

local function smoke(position: Vector3)
	FxBursts.Emit(position, FLAME.Smoke, {
		color = ColorSequence.new(FLAME.SmokeDark, FLAME.SmokeLight),
		size = FxArena.Fade(2, 7),
		transparency = FxArena.Fade(0.45, 1),
		lifetime = NumberRange.new(1.2, 2.2),
		speed = NumberRange.new(3, 8),
		spread = Vector2.new(35, 35),
		acceleration = Vector3.new(FxArena.wind * 0.5, 4, 0),
		drag = 1.5,
		rotation = NumberRange.new(0, 360),
		rotSpeed = SMOKE_SPIN,
	}, Vector3.yAxis)
end

function FxFlame.Reset(folder: Folder?)
	parent = folder
end

-- The wind-up at the barrel before the sneeze: a glow swells while air is sucked into it.
function FxFlame.Inhale(x: number, y: number, seconds: number, color: Color3)
	local origin = FxArena.World(x, y, 0)
	local glow = FxBlasts.GlowBall(origin, 0.4, color, seconds + 0.1)
	if glow then
		glow.Transparency = 0.3
		local goal = { Size = Vector3.one * FLAME.InhaleSize, Color = FLAME.Hot[2], Transparency = 0.1 }
		FxArena.Tween(glow, seconds, goal, SINE, IN)
	end
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(FLAME.InhaleWisps) do
		local theta = rng:NextNumber(0, math.pi * 2)
		local start = origin + Vector3.new(math.cos(theta), math.sin(theta), 0) * rng:NextNumber(3, 5)
		local wisp = FxBlasts.GlowBall(start, 0.5, WHITE:Lerp(color, 0.3), seconds + 0.1)
		if wisp then
			wisp.Transparency = 0.4
			FxArena.Tween(wisp, seconds, { Position = origin, Size = Vector3.one * 0.1, Transparency = 1 }, QUAD, IN)
		end
	end
end

-- The sneeze itself, from the cone the server resolved: a hot core jet, flame tongues licking out along every
-- ray up to where the ground stopped it, fire and soot where it hit the ground, then embers and smoke.
function FxFlame.Sneeze(cone: { [string]: any }, weaponId: any)
	local x, y, angle = number(cone.x), number(cone.y), number(cone.angle)
	local range, half = number(cone.range), number(cone.half)
	if not x or not y or not angle or not range or not half then
		return
	end
	local rays = readRays(cone, x, y, angle, half)
	if #rays == 0 then
		local direction = Vector3.new(math.cos(math.rad(angle)), math.sin(math.rad(angle)), 0)
		local tip = Vector3.new(x, y, 0) + direction * range
		rays = { { x = tip.X, y = tip.Y, direction = direction, length = range, grounded = false } }
	end
	local origin = FxArena.World(x, y, 0)
	local axis = rays[math.ceil(#rays / 2)]

	jet(origin, angle, axis.length, FLAME.JetWidth, FLAME.Mid[2], true)
	jet(origin, angle, axis.length * 0.8, FLAME.CoreWidth, FLAME.Hot[1], false)
	if axis.length >= FLAME.AuthoredMinReach then
		FxVfx.Aimed(weaponId, origin, axis.length, angle, FLAME.AuthoredFacing, 0)
	end

	local rng = FxArena.rng
	local licks = FxArena.Count(FLAME.Licks)
	for index = 1, licks do
		local ray = FxArena.Pick(rays)
		later((index - 1) / licks * (FLAME.Seconds - FLAME.LickSeconds), function()
			lick(origin, ray)
		end)
	end

	local grounded = {}
	for _, ray in rays do
		if ray.grounded and ray.length > 0.5 then
			table.insert(grounded, ray)
		end
	end
	if #grounded > 0 then
		for index = 1, FxArena.Count(FLAME.GroundLicks) do
			local ray = FxArena.Pick(grounded)
			local spot = ray.x + ray.direction.X * rng:NextNumber(-1, 3)
			later(FLAME.GushSeconds + (index - 1) / FLAME.GroundLicks * FLAME.Seconds * 0.7, function()
				groundLick(spot)
			end)
		end
		for _, ray in grounded do
			FxScorches.Lay(ray.x, FLAME.ScorchWidth)
		end
	end

	embers(origin, rays)
	later(FLAME.Seconds * 0.5, function()
		smoke(FxArena.World(axis.x, axis.y, 0))
		smoke(FxArena.World(rays[1].x, rays[1].y, 0))
		smoke(FxArena.World(rays[#rays].x, rays[#rays].y, 0))
	end)
end

return FxFlame
