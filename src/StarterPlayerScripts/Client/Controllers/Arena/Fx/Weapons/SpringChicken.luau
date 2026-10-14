--!strict

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local GOLD = Color3.fromRGB(255, 206, 60)
local ORANGE = Color3.fromRGB(255, 150, 50)
local TRAIL_DIM = Color3.fromRGB(255, 236, 200)
local FEATHERS = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 244, 222), Color3.fromRGB(255, 226, 190) }
local FEATHER_SIZE = Vector3.new(0.25, 0.9, 0.45)
local FEATHER_GAP = 1.1
local FEATHER_LIFT = 3.2
local FEATHER_TILT = CFrame.Angles(0, 0, -0.4)
local SQUASH_SECONDS = 0.14
local SQUASH = 0.3
local TRAIL_LIFETIME = 0.4
local TRAIL_WIDTH = 1
local TRAIL_STEP = 0.25
local BLAST_FEATHERS = 18
local FEATHER_SPEED = 24
local FEATHER_LIFE = 1.6
local FEATHER_GRAVITY = SceneryConfig.Fx.Debris.Gravity * 0.12
local FLASH_SECONDS = 0.25
local BOUNCE_PITCH_STEP = 0.15
local DUST = Color3.fromRGB(200, 170, 130)
local BOUNCE_FEATHERS = 4
-- After each bounce the chicken does a proud somersault in the direction it is heading.
local FLIP_SECONDS = 0.45
-- One last feather see-saws down over the crater after the blast.
local DRIFT_HEIGHT = 9
local DRIFT_SECONDS = 2.2
local DRIFT_SWING = 2.2
local DRIFT_SWINGS = 3
local DRIFT_TILT = 0.7
local DRIFT_FADE = 0.4
local DRIFT_DELAY = 0.3

local Kit: FxKitTypes.Kit = {}

-- Sample times where the path stops falling and starts rising: the ground bounces.
local function bounceTimes(samples: { { number } }): { number }
	local times = {}
	for index = 2, #samples - 1 do
		local y = samples[index][2]
		if y <= samples[index - 1][2] and y < samples[index + 1][2] then
			table.insert(times, (index - 1) * Ballistics.SampleSeconds)
		end
	end
	return times
end

local function addTrail(body: Model): Trail?
	local part = body:FindFirstChildWhichIsA("BasePart", true)
	if not part then
		return nil
	end
	local top = Instance.new("Attachment")
	top.Position = ArenaScale.Vector(Vector3.new(0, TRAIL_WIDTH / 2, 0))
	top.Parent = part
	local bottom = Instance.new("Attachment")
	bottom.Position = ArenaScale.Vector(Vector3.new(0, -TRAIL_WIDTH / 2, 0))
	bottom.Parent = part
	local trail = Instance.new("Trail")
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = TRAIL_LIFETIME
	trail.MinLength = ArenaScale.Studs(0.1)
	trail.FaceCamera = true
	trail.WidthScale = FxArena.Fade(1, 0)
	trail.Parent = part
	return trail
end

local function puffFeathers(position: Vector3, count: number, speed: number)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(count) do
		local theta = rng:NextNumber(0, math.pi * 2)
		FxBits.Spawn({
			position = position,
			velocity = Vector3.new(math.cos(theta), math.sin(theta), 0) * speed * rng:NextNumber(0.4, 1),
			size = FEATHER_SIZE,
			color = FxArena.Pick(FEATHERS),
			life = FEATHER_LIFE * rng:NextNumber(0.7, 1.2),
			gravity = FEATHER_GRAVITY,
			neon = false,
			grounded = true,
		})
	end
end

local function driftFeather(center: Vector3)
	local folder = FxDraw.Folder()
	if not folder then
		return
	end
	local model = Instance.new("Model")
	model.Name = "DriftFeather"
	local feather = SceneryParts.Part("Feather", FEATHER_SIZE * 2, FEATHERS[1], CFrame.new(), model)
	model.PrimaryPart = feather
	model.Parent = folder
	local x = center.X - FxArena.origin.X
	local floor = FxArena.origin.Y + Terrain.HeightAt(FxArena.heights, x) + 0.5
	local top = center.Y + DRIFT_HEIGHT
	FxKitArt.Fly(model, DRIFT_SECONDS, function(t: number): CFrame
		local swing = math.sin(t * math.pi * 2 * DRIFT_SWINGS)
		local y = top + (floor - top) * t
		return CFrame.new(center.X + swing * DRIFT_SWING, y, center.Z) * CFrame.Angles(0, 0, swing * DRIFT_TILT)
	end)
	FxArena.Tween(feather, DRIFT_FADE, { Transparency = 1 }, nil, nil, FxArena.Real(DRIFT_SECONDS))
	task.delay(FxArena.Real(DRIFT_SECONDS) + DRIFT_FADE + 0.1, model.Destroy, model)
end

local function brighten(trail: Trail, bounces: number)
	local glow = math.clamp(bounces * TRAIL_STEP, 0, 1)
	trail.Color = ColorSequence.new(TRAIL_DIM:Lerp(GOLD, glow), ORANGE)
	trail.LightEmission = glow * 0.4
	trail.Transparency = FxArena.Fade(0.6 - 0.5 * glow, 1)
end

function Kit.Look(_info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return { spin = 0, trail = false }
end

-- Each bounce squashes the springs, lights one more gold feather over its head and brightens its trail.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local folder = FxDraw.Folder()
	if not folder then
		return nil
	end
	local times = bounceTimes(info.samples)
	local feathers: { Part } = {}
	local trail: Trail? = nil
	local baseScale: number? = nil
	local lit, squashed = 0, 0
	local last: Vector3? = nil
	local heading = 1
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			local previous = last
			if previous and math.abs(position.X - previous.X) > 1e-3 then
				heading = if position.X > previous.X then 1 else -1
			end
			last = position
			if body and not baseScale then
				baseScale = body:GetScale()
				trail = addTrail(body)
				if trail then
					brighten(trail, 0)
				end
			end
			while lit < #times and elapsed >= times[lit + 1] do
				lit += 1
				FxSound.Cue(info.weaponId, "Bounce", position, 1 + (lit - 1) * BOUNCE_PITCH_STEP)
				if lit == 1 then
					FxSound.Cue(info.weaponId, "Cluck", position)
				end
				local feather = SceneryParts.Part("Feather", FEATHER_SIZE, GOLD, CFrame.new(position), folder)
				table.insert(feathers, feather)
				puffFeathers(position, BOUNCE_FEATHERS, FEATHER_SPEED * 0.5)
				FxKitArt.Puff(position, 4, DUST, 0.6)
				if trail then
					brighten(trail, lit)
				end
			end
			for index, feather in feathers do
				local x = (index - (#feathers + 1) / 2) * FEATHER_GAP
				local spot = position + Vector3.new(x, FEATHER_LIFT, FxDraw.FrontZ)
				feather.CFrame = CFrame.new(ArenaScale.Out(spot)) * FEATHER_TILT
			end
			local scale = baseScale
			if body and scale then
				local since = if lit > 0 then elapsed - times[lit] else math.huge
				local squash = if since < SQUASH_SECONDS then SQUASH * (1 - since / SQUASH_SECONDS) else 0
				if squash ~= squashed then
					squashed = squash
					body:ScaleTo(scale * (1 - squash))
				end
				local flip = math.clamp((since - SQUASH_SECONDS) / FLIP_SECONDS, 0, 1)
				if flip > 0 and flip < 1 then
					local turn = -heading * math.pi * 2 * (1 - (1 - flip) ^ 2)
					body:PivotTo(body:GetPivot() * CFrame.Angles(0, 0, turn))
				end
			end
		end,
		Finish = function()
			for _, feather in feathers do
				feather:Destroy()
			end
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	local flash = FxBlasts.GlowBall(center, radius * 0.5, ORANGE, FLASH_SECONDS)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius * 1.4, Transparency = 1 })
	end
	puffFeathers(center, BLAST_FEATHERS, FEATHER_SPEED)
	FxSound.Cue(data.weaponId, "Squawk", center)
	FxDraw.Later(DRIFT_DELAY, function()
		driftFeather(center)
	end)
end

return Kit
