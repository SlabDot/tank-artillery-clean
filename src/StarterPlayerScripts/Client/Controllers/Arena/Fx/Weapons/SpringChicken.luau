--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBits = require(script.Parent.Parent:WaitForChild("FxBits"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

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
local FLASH_SECONDS = 0.35
local BOUNCE_PITCH_STEP = 0.15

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
	top.Position = Vector3.new(0, TRAIL_WIDTH / 2, 0)
	top.Parent = part
	local bottom = Instance.new("Attachment")
	bottom.Position = Vector3.new(0, -TRAIL_WIDTH / 2, 0)
	bottom.Parent = part
	local trail = Instance.new("Trail")
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = TRAIL_LIFETIME
	trail.FaceCamera = true
	trail.WidthScale = FxArena.Fade(1, 0)
	trail.Parent = part
	return trail
end

local function brighten(trail: Trail, bounces: number)
	local glow = math.clamp(bounces * TRAIL_STEP, 0, 1)
	trail.Color = ColorSequence.new(TRAIL_DIM:Lerp(GOLD, glow), ORANGE)
	trail.LightEmission = glow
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
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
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
				local feather = SceneryParts.Part("Feather", FEATHER_SIZE, GOLD, CFrame.new(position), folder, {
					material = Enum.Material.Neon,
				})
				table.insert(feathers, feather)
				if trail then
					brighten(trail, lit)
				end
			end
			for index, feather in feathers do
				local x = (index - (#feathers + 1) / 2) * FEATHER_GAP
				feather.CFrame = CFrame.new(position + Vector3.new(x, FEATHER_LIFT, FxDraw.FrontZ)) * FEATHER_TILT
			end
			local scale = baseScale
			if body and scale then
				local since = if lit > 0 then elapsed - times[lit] else math.huge
				local squash = if since < SQUASH_SECONDS then SQUASH * (1 - since / SQUASH_SECONDS) else 0
				if squash ~= squashed then
					squashed = squash
					body:ScaleTo(scale * (1 - squash))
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
	local flash = FxBlasts.GlowBall(center, radius * 0.5, ORANGE, FLASH_SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius * 1.4, Transparency = 1 })
	end
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(BLAST_FEATHERS) do
		local theta = rng:NextNumber(0, math.pi * 2)
		FxBits.Spawn({
			position = center,
			velocity = Vector3.new(math.cos(theta), math.sin(theta), 0) * FEATHER_SPEED * rng:NextNumber(0.4, 1),
			size = FEATHER_SIZE,
			color = FxArena.Pick(FEATHERS),
			life = FEATHER_LIFE * rng:NextNumber(0.7, 1.2),
			gravity = FEATHER_GRAVITY,
			neon = false,
			grounded = true,
		})
	end
end

return Kit
