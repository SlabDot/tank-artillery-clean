--!strict
local TweenService = game:GetService("TweenService")

local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxCamera = require("../FxCamera")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local VIOLET = Color3.fromRGB(170, 110, 255)
local GLOW = Color3.fromRGB(240, 200, 255)
local WHITE = Color3.new(1, 1, 1)
local CRACKER_COLORS = {
	Color3.fromRGB(255, 160, 50),
	Color3.fromRGB(255, 200, 80),
	Color3.fromRGB(240, 120, 40),
}
local SPRINKLES = { Color3.fromRGB(255, 120, 200), Color3.fromRGB(120, 230, 255), Color3.fromRGB(255, 230, 90) }
local METEOR_SIZE = 1.4
local CRACKER_SIZE = 0.5
local METEOR_SPIN = 4
local WOBBLE_SPEED = 16
local WOBBLE = 0.2
local SPRINKLE_EVERY = 0.07
local SPRINKLE_SIZE = 0.35
local STRIP_DEPTH = 4
local STRIP_THICKNESS = 0.5
local BEAM_HEIGHT = 30
local BEAM_DEPTH = 0.2
local STRIP_POP_SECONDS = 0.3
local STRIP_FADE_SECONDS = 0.25
local STRIP_STAGGER = 0.12
local BLINK_SECONDS = 0.18
local DEFAULT_STRIP_WIDTH = 10
local FRAGMENTS = 9
local FRAGMENT_SPEED = 24
-- A landing jelly snack squashes flat, springs back up taller than it was, then pops.
local SPLAT_SIZE = 3.2
local SQUASH = Vector3.new(2, 0.45, 1.4)
local STRETCH = Vector3.new(0.8, 1.35, 0.8)
local SQUASH_SECONDS = 0.08
local STRETCH_SECONDS = 0.12
local POP_SECONDS = 0.22
local CRUMB_DELAY = 0.15
local WEAPON_ID = "SpaceSnacks"
local STRIP_PITCH_STEP = 0.12

-- The camera holds wide over the marked spots until the last drop lands, so the whole strike reads at once.
local FRAME_WIDTH = 170
local FRAME_PAD = 60
local FRAME_LIFT = 14
local FRAME_TAIL = 0.5

local Kit: FxKitTypes.Kit = {}

local function frameMarks(marks: { any })
	local low, high, lastAt = math.huge, -math.huge, 0
	for _, row in marks do
		local x = if type(row) == "table" then FxDraw.Number(row[1]) else nil
		local seconds = if type(row) == "table" then FxDraw.Number(row[2]) else nil
		if x and seconds then
			low, high, lastAt = math.min(low, x), math.max(high, x), math.max(lastAt, seconds)
		end
	end
	if low > high then
		return
	end
	local centre = (low + high) / 2
	local ground = Terrain.HeightAt(FxArena.heights, centre)
	local width = math.max(FRAME_WIDTH, high - low + FRAME_PAD)
	FxCamera.Frame(FxDraw.At(centre, ground + FRAME_LIFT), width, lastAt + FRAME_TAIL)
end

-- A jelly snack meteor: a wobbly violet shell with a pale core and star crackers stuck in it.
local function meteor(): Model
	local model = Instance.new("Model")
	model.Name = "SnackMeteor"
	local look = { transparency = 0.2 }
	local shell = SceneryParts.Blob("Shell", Vector3.one * METEOR_SIZE, VIOLET, CFrame.new(), model, look)
	SceneryParts.Ball("Core", METEOR_SIZE * 0.6, GLOW, Vector3.zero, model)
	for index, color in CRACKER_COLORS do
		local theta = index * math.pi * 2 / #CRACKER_COLORS
		local offset = Vector3.new(math.cos(theta), math.sin(theta), 0.4) * METEOR_SIZE * 0.45
		local cframe = CFrame.new(offset) * CFrame.Angles(theta, theta * 0.5, math.pi / 4)
		SceneryParts.Part("Cracker", Vector3.one * CRACKER_SIZE, color, cframe, model)
	end
	model.PrimaryPart = shell
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	return model
end

-- The shell jiggles like jelly on the way down and sheds a few sprinkles.
local function wobble(): FxKitTypes.Rider
	local mesh: SpecialMesh? = nil
	local nextSprinkle = 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if body and not mesh then
				local shell = body:FindFirstChild("Shell")
				mesh = if shell then shell:FindFirstChildOfClass("SpecialMesh") else nil
			end
			local jelly = mesh
			if jelly then
				local amount = math.sin(elapsed * WOBBLE_SPEED) * WOBBLE
				jelly.Scale = Vector3.new(1 + amount, 1 - amount, 1 + amount * 0.5)
			end
			if elapsed < nextSprinkle or FxArena.quality.low then
				return
			end
			nextSprinkle = elapsed + SPRINKLE_EVERY
			local rng = FxArena.rng
			local spot = position + Vector3.new(rng:NextNumber(-0.6, 0.6), rng:NextNumber(-0.6, 0.6), 0)
			local size = Vector3.new(SPRINKLE_SIZE * 2, SPRINKLE_SIZE, SPRINKLE_SIZE)
			local cframe = CFrame.new(spot) * CFrame.Angles(0, 0, rng:NextNumber(0, math.pi))
			local bit = FxKitArt.Piece("Sprinkle", size, FxArena.Pick(SPRINKLES), cframe, 0.6)
			if bit then
				FxArena.Tween(bit, 0.6, { Position = spot + Vector3.new(0, 1.5, 0), Transparency = 1 })
			end
		end,
	}
end

local function fadeAway(parts: { BasePart })
	for _, part in parts do
		if part.Parent then
			FxArena.Tween(part, STRIP_FADE_SECONDS, { Transparency = 1 })
			task.delay(STRIP_FADE_SECONDS + 0.05, part.Destroy, part)
		end
	end
end

-- A glowing band on the ground with a faint column of light over it, blinking until its wave of meteors lands.
local function strip(x: number, width: number, seconds: number, delay: number, pitch: number)
	FxDraw.Later(delay, function()
		local container = FxDraw.Folder()
		if not container then
			return
		end
		local surface = Terrain.HeightAt(FxArena.heights, x)
		FxSound.Cue(WEAPON_ID, "Strip", FxArena.World(x, surface, 0), pitch)
		local band = SceneryParts.Part(
			"SnackStrip",
			Vector3.new(0.1, STRIP_THICKNESS, STRIP_DEPTH),
			VIOLET,
			CFrame.new(FxArena.World(x, surface + STRIP_THICKNESS / 2, 0)),
			container,
			{ transparency = 0.25 }
		)
		local beam = SceneryParts.Part(
			"SnackBeam",
			Vector3.new(0.1, BEAM_HEIGHT, BEAM_DEPTH),
			VIOLET,
			CFrame.new(FxArena.World(x, surface + BEAM_HEIGHT / 2, -1)),
			container,
			{ transparency = 0.85 }
		)
		FxArena.Tween(band, STRIP_POP_SECONDS, { Size = Vector3.new(width, STRIP_THICKNESS, STRIP_DEPTH) })
		FxArena.Tween(beam, STRIP_POP_SECONDS, { Size = Vector3.new(width, BEAM_HEIGHT, BEAM_DEPTH) })
		local lasts = math.max(FxArena.Real(seconds - delay), STRIP_POP_SECONDS)
		local blinks = math.max(0, math.floor(lasts / (BLINK_SECONDS * 2)) - 1)
		local sine, both = Enum.EasingStyle.Sine, Enum.EasingDirection.InOut
		local blink = TweenInfo.new(BLINK_SECONDS, sine, both, blinks, true, STRIP_POP_SECONDS)
		TweenService:Create(band, blink, { Transparency = 0.65, Color = GLOW }):Play()
		local parts: { BasePart } = { band, beam }
		task.delay(lasts, fadeAway, parts)
	end)
end

local function jellySplat(position: Vector3)
	local container = FxDraw.Folder()
	if not container then
		return
	end
	local seconds = SQUASH_SECONDS + STRETCH_SECONDS + POP_SECONDS
	local blob = SceneryParts.Blob("SnackSplat", Vector3.one * SPLAT_SIZE, VIOLET, CFrame.new(position), container, {
		transparency = 0.25,
	})
	local floor = position - Vector3.new(0, SPLAT_SIZE / 2, 0)
	local function at(scale: Vector3): CFrame
		return CFrame.new(floor + Vector3.new(0, SPLAT_SIZE * scale.Y / 2, 0))
	end
	local squash, stretch = SQUASH * SPLAT_SIZE, STRETCH * SPLAT_SIZE
	local quad, back, out = Enum.EasingStyle.Quad, Enum.EasingStyle.Back, Enum.EasingDirection.Out
	FxArena.Tween(blob, SQUASH_SECONDS, { Size = squash, CFrame = at(SQUASH) }, quad, out)
	FxArena.Tween(blob, STRETCH_SECONDS, { Size = stretch, CFrame = at(STRETCH) }, back, out, SQUASH_SECONDS)
	local popAt = SQUASH_SECONDS + STRETCH_SECONDS
	FxArena.Tween(blob, POP_SECONDS, { Size = stretch * 1.6, Transparency = 1, Color = GLOW }, quad, out, popAt)
	task.delay(seconds + 0.1, blob.Destroy, blob)
	task.delay(popAt, function()
		if FxArena.active then
			FxSound.Cue(WEAPON_ID, "Jelly", position, FxArena.rng:NextNumber(0.95, 1.1))
			FxKitArt.Stars(position + Vector3.new(0, 1, 0), 4, SPRINKLES, 0.6, 4, 0.25)
		end
	end)
end

local function impact(x: number, y: number)
	local position = FxDraw.At(x, y)
	FxSound.Cue(WEAPON_ID, "Crunch", position)
	FxDraw.Spray(position, FRAGMENTS, CRACKER_COLORS, FRAGMENT_SPEED, false, 1.2)
	jellySplat(position + Vector3.new(0, SPLAT_SIZE / 2, 0))
end

-- After the last wave, every strip coughs up a little cloud of crumbs: the snack is finished.
local function crumbs(marks: { any }, lastAt: number)
	FxDraw.Later(lastAt + CRUMB_DELAY, function()
		for index, row in marks do
			local x = if type(row) == "table" then FxDraw.Number(row[1]) else nil
			if x then
				local top = FxDraw.At(x, Terrain.HeightAt(FxArena.heights, x))
				FxDraw.Spray(top, 5, CRACKER_COLORS, 12, false, 0.9)
				FxKitArt.Puff(top, 3, VIOLET:Lerp(WHITE, 0.4), 0.6)
				FxSound.Cue(WEAPON_ID, "Crunch", top, 0.8 + index * 0.1)
			end
		end
	end)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind ~= "Drop" then
		return nil
	end
	return { build = meteor, spin = METEOR_SPIN, trailColor = VIOLET }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	return if info.kind == "Drop" then wobble() else nil
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = data.fx
	local marks = if type(fx) == "table" then fx.marks else nil
	if type(marks) == "table" then
		frameMarks(marks)
		local width = FxDraw.Number(fx.markWidth) or DEFAULT_STRIP_WIDTH
		local lastAt = 0
		for index, row in marks do
			local x = if type(row) == "table" then FxDraw.Number(row[1]) else nil
			local seconds = if type(row) == "table" then FxDraw.Number(row[2]) else nil
			if x and seconds then
				lastAt = math.max(lastAt, seconds)
				strip(x, width, seconds, (index - 1) * STRIP_STAGGER, 1 + (index - 1) * STRIP_PITCH_STEP)
			end
		end
		crumbs(marks, lastAt)
		return
	end
	local x, y = FxDraw.Number(data.x), FxDraw.Number(data.y)
	if x and y then
		impact(x, y)
	end
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.marks ~= nil
end

return Kit
