--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local FxArena = require(script.Parent:WaitForChild("FxArena"))
local FxBits = require(script.Parent:WaitForChild("FxBits"))
local FxLabels = require(script.Parent:WaitForChild("FxLabels"))
local SceneryParts = require(script.Parent:WaitForChild("SceneryParts"))

local DEBRIS = SceneryConfig.Fx.Debris
local WHITE = Color3.new(1, 1, 1)
local RING_THICKNESS = 8
local BOLT_SEGMENTS = 6
local BOLT_JITTER = 2.5
local BOLT_WIDTH = 0.6
local HULL_LIFT = 1.5

-- Shells and blasts sit at z = 0; drawing a little in front keeps it from hiding inside them.
local FxDraw = {
	FrontZ = 2,
}

local parent: Folder? = nil

function FxDraw.Reset(folder: Folder?)
	parent = folder
end

function FxDraw.Folder(): Folder?
	return parent
end

function FxDraw.Number(value: any): number?
	return if type(value) == "number" and value == value then value else nil
end

function FxDraw.At(x: number, y: number): Vector3
	return FxArena.World(x, y, FxDraw.FrontZ)
end

function FxDraw.Hull(userId: any): Vector3?
	local spot = if type(userId) == "number" then FxArena.tankSpots[userId] else nil
	return if spot then FxArena.World(spot.x, spot.y + HULL_LIFT, FxDraw.FrontZ) else nil
end

-- Runs `run` after `delay` unless the arena (or range stage) it was drawn for has ended meanwhile.
function FxDraw.Later(delay: number, run: () -> ())
	local folders = FxArena.folders
	local root = if folders then folders.root else nil
	task.delay(FxArena.Real(delay), function()
		local now = FxArena.folders
		if FxArena.active and now and now.root == root then
			run()
		end
	end)
end

function FxDraw.Neon(name: string, size: Vector3, color: Color3, cframe: CFrame, seconds: number): Part?
	local container = parent
	if not container then
		return nil
	end
	local part = SceneryParts.Part(name, size, color, cframe, container, { material = Enum.Material.Neon })
	task.delay(seconds + 0.1, part.Destroy, part)
	return part
end

function FxDraw.Spray(position: Vector3, count: number, colors: { Color3 }, speed: number, neon: boolean, life: number)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(count) do
		local theta = math.rad(rng:NextNumber(10, 170))
		local direction = Vector3.new(math.cos(theta), math.sin(theta), rng:NextNumber(-0.2, 0.2))
		FxBits.Spawn({
			position = position,
			velocity = direction * speed * rng:NextNumber(0.5, 1),
			size = Vector3.one * rng:NextNumber(0.35, 0.8),
			color = FxArena.Pick(colors),
			life = life * rng:NextNumber(0.8, 1.2),
			gravity = DEBRIS.Gravity * 0.6,
			neon = neon,
			grounded = not neon,
		})
	end
end

-- A flat ring on the arena plane growing from `from` to `to` studs of radius.
function FxDraw.Ring(x: number, y: number, from: number, to: number, seconds: number, color: Color3)
	FxLabels.Ring(FxDraw.At(x, y), {
		from = from * 2,
		to = to * 2,
		color = color,
		seconds = seconds,
		thickness = RING_THICKNESS,
		delay = 0,
	})
end

function FxDraw.Bolt(a: Vector3, b: Vector3, color: Color3, seconds: number, width: number?)
	local rng = FxArena.rng
	local thickness = width or BOLT_WIDTH
	local previous = a
	for index = 1, BOLT_SEGMENTS do
		local point = a:Lerp(b, index / BOLT_SEGMENTS)
		if index < BOLT_SEGMENTS then
			point += Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), 0) * BOLT_JITTER
		end
		local length = (point - previous).Magnitude
		local cframe = CFrame.lookAt((previous + point) / 2, point)
		local segment = FxDraw.Neon("Zap", Vector3.new(thickness, thickness, length), color:Lerp(WHITE, 0.4), cframe, seconds)
		if not segment then
			return
		end
		FxArena.Tween(segment, seconds, { Transparency = 1 })
		previous = point
	end
end

return FxDraw
