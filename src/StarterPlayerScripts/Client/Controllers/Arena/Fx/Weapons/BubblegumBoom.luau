--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

local SPECIAL = SceneryConfig.Fx.Special
local VISUALS = WeaponConfig.Visuals
local PULL_RADIUS = WeaponConfig.Weapons.BubblegumBoom.tune.pullRadius
local PINK = Color3.fromRGB(255, 110, 190)
local WHITE = Color3.new(1, 1, 1)
local QUAD = Enum.EasingStyle.Quad
local IN = Enum.EasingDirection.In
local DOME_SCALE = 1.8
local INFLATE_SECONDS = 0.4
local RIBBON_CURL = math.rad(70)
local STAR_SPIKES = 8
local STAR_SECONDS = 0.35
local PULL_SOUND_DELAY = 0.15

local Kit: FxKitTypes.Kit = {}

local function dome(): Model
	local model = Instance.new("Model")
	model.Name = "GumDome"
	SceneryParts.Blob("Dome", Vector3.new(6, 6, 6), PINK, CFrame.new(), model, {
		material = Enum.Material.Glass,
		transparency = 0.45,
	})
	SceneryParts.Ball("Shine", 0.9, WHITE, Vector3.new(-1.4, 1.6, 2.2), model, { material = Enum.Material.Neon })
	model.WorldPivot = CFrame.new()
	return model
end

-- Gum ribbons swing in from the edge of the pull and curl into the centre.
local function ribbons(x: number, y: number, radius: number, seconds: number)
	FxDraw.Ring(x, y, radius, 1, seconds, PINK)
	local center = FxDraw.At(x, y)
	local size = Vector3.new(SPECIAL.PullStreakWidth, SPECIAL.PullStreakWidth, SPECIAL.PullStreakLength)
	local count = FxArena.Count(SPECIAL.PullStreaks)
	local spin = FxArena.rng:NextNumber(0, math.pi * 2)
	for index = 1, count do
		local theta = spin + math.pi * 2 * index / count
		local start = center + Vector3.new(math.cos(theta), math.sin(theta), 0) * radius
		local streak = FxDraw.Neon("Gum", size, PINK:Lerp(WHITE, 0.3), CFrame.lookAt(start, center), seconds)
		if not streak then
			return
		end
		local curled = theta + RIBBON_CURL
		local near = center + Vector3.new(math.cos(curled), math.sin(curled), 0) * SPECIAL.PullStreakLength * 0.5
		FxArena.Tween(streak, seconds, { CFrame = CFrame.lookAt(near, center), Transparency = 1 }, QUAD, IN)
	end
end

local function starburst(x: number, y: number, radius: number)
	local center = FxDraw.At(x, y)
	local pop = FxBlasts.GlowBall(center, radius * 0.4, PINK, STAR_SECONDS + 0.1)
	if pop then
		FxArena.Tween(pop, STAR_SECONDS, { Size = Vector3.one * radius * 1.4, Transparency = 1 })
	end
	for index = 1, STAR_SPIKES do
		local theta = math.pi * 2 * (index - 0.5) / STAR_SPIKES
		local direction = Vector3.new(math.cos(theta), math.sin(theta), 0)
		local spike =
			FxDraw.Neon("Star", Vector3.new(0.6, 0.6, 1), PINK, CFrame.lookAt(center, center + direction), STAR_SECONDS)
		if spike then
			local tip = center + direction * radius * 0.6
			FxArena.Tween(spike, STAR_SECONDS, {
				Size = Vector3.new(0.1, 0.1, radius * 1.2),
				CFrame = CFrame.lookAt(tip, tip + direction),
				Transparency = 1,
			})
		end
	end
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.resting then
		return { build = dome, spin = 0, scale = DOME_SCALE }
	end
	return { spin = 2, trailColor = PINK }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if not info.resting then
		return nil
	end
	local spot = info.samples[1]
	ribbons(spot[1], spot[2], PULL_RADIUS, VISUALS.PullSeconds)
	local where = FxDraw.At(spot[1], spot[2])
	FxSound.Cue(info.weaponId, "Inflate", where)
	FxDraw.Later(PULL_SOUND_DELAY, function()
		FxSound.Cue(info.weaponId, "Pull", where)
	end)
	local scale: number? = nil
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			if not body or elapsed > INFLATE_SECONDS * 2 then
				return
			end
			scale = scale or body:GetScale()
			body:ScaleTo((scale :: number) * (0.2 + 0.8 * math.min(1, elapsed / INFLATE_SECONDS)))
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	starburst(x, y, radius)
	local pull = if type(data.fx) == "table" then data.fx.pull else nil
	local reach = if type(pull) == "table" then FxDraw.Number(pull.radius) else nil
	if reach then
		FxSound.Cue(data.weaponId, "Snap", FxDraw.At(x, y))
		ribbons(x, y, reach * 0.5, VISUALS.SnapSeconds)
	end
end

return Kit
