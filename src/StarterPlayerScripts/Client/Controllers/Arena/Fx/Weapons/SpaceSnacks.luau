--!strict

local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local FxArena = require("../FxArena")
local FxCamera = require("../FxCamera")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local VIOLET = Color3.fromRGB(170, 110, 255)
local GLOW = Color3.fromRGB(240, 200, 255)
local CRACKER_COLORS = {
	Color3.fromRGB(255, 160, 50),
	Color3.fromRGB(255, 200, 80),
	Color3.fromRGB(240, 120, 40),
}
local METEOR_SIZE = 1.4
local CRACKER_SIZE = 0.5
local METEOR_SPIN = 4
local STRIP_DEPTH = 4
local STRIP_THICKNESS = 0.5
local BEAM_HEIGHT = 30
local BEAM_DEPTH = 0.2
local STRIP_POP_SECONDS = 0.3
local STRIP_FADE_SECONDS = 0.25
local STRIP_STAGGER = 0.12
local DEFAULT_STRIP_WIDTH = 10
local FRAGMENTS = 9
local FRAGMENT_SPEED = 24
local PUFF_SECONDS = 0.4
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

-- A glowing snack meteor: a violet shell with a pale core and star crackers stuck in it.
local function meteor(): Model
	local model = Instance.new("Model")
	model.Name = "SnackMeteor"
	SceneryParts.Ball("Shell", METEOR_SIZE, VIOLET, Vector3.zero, model, {
		material = Enum.Material.SmoothPlastic,
		transparency = 0.2,
	})
	SceneryParts.Ball("Core", METEOR_SIZE * 0.6, GLOW, Vector3.zero, model, { material = Enum.Material.SmoothPlastic })
	for index, color in CRACKER_COLORS do
		local theta = index * math.pi * 2 / #CRACKER_COLORS
		local offset = Vector3.new(math.cos(theta), math.sin(theta), 0.4) * METEOR_SIZE * 0.45
		local cframe = CFrame.new(offset) * CFrame.Angles(theta, theta * 0.5, math.pi / 4)
		SceneryParts.Part("Cracker", Vector3.one * CRACKER_SIZE, color, cframe, model)
	end
	model.WorldPivot = CFrame.new()
	return model
end

local function fadeAway(parts: { BasePart })
	for _, part in parts do
		if part.Parent then
			FxArena.Tween(part, STRIP_FADE_SECONDS, { Transparency = 1 })
			task.delay(STRIP_FADE_SECONDS + 0.05, part.Destroy, part)
		end
	end
end

-- A glowing band on the ground with a faint column of light over it, until its wave of meteors lands.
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
			{ material = Enum.Material.SmoothPlastic, transparency = 0.25 }
		)
		local beam = SceneryParts.Part(
			"SnackBeam",
			Vector3.new(0.1, BEAM_HEIGHT, BEAM_DEPTH),
			VIOLET,
			CFrame.new(FxArena.World(x, surface + BEAM_HEIGHT / 2, -1)),
			container,
			{ material = Enum.Material.SmoothPlastic, transparency = 0.85 }
		)
		FxArena.Tween(band, STRIP_POP_SECONDS, { Size = Vector3.new(width, STRIP_THICKNESS, STRIP_DEPTH) })
		FxArena.Tween(beam, STRIP_POP_SECONDS, { Size = Vector3.new(width, BEAM_HEIGHT, BEAM_DEPTH) })
		local parts: { BasePart } = { band, beam }
		task.delay(math.max(FxArena.Real(seconds - delay), STRIP_POP_SECONDS), fadeAway, parts)
	end)
end

local function impact(x: number, y: number)
	local position = FxDraw.At(x, y)
	FxSound.Cue(WEAPON_ID, "Crunch", position)
	FxDraw.Spray(position, FRAGMENTS, CRACKER_COLORS, FRAGMENT_SPEED, false, 1.2)
	local container = FxDraw.Folder()
	if not container then
		return
	end
	local puff = SceneryParts.Ball("SnackPuff", 1, VIOLET, position, container, {
		material = Enum.Material.Neon,
		transparency = 0.3,
	})
	FxArena.Tween(puff, PUFF_SECONDS, { Size = Vector3.one * 7, Transparency = 1 })
	task.delay(PUFF_SECONDS + 0.05, puff.Destroy, puff)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind ~= "Drop" then
		return nil
	end
	return { build = meteor, spin = METEOR_SPIN, trailColor = VIOLET }
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = data.fx
	local marks = if type(fx) == "table" then fx.marks else nil
	if type(marks) == "table" then
		frameMarks(marks)
		local width = FxDraw.Number(fx.markWidth) or DEFAULT_STRIP_WIDTH
		for index, row in marks do
			local x = if type(row) == "table" then FxDraw.Number(row[1]) else nil
			local seconds = if type(row) == "table" then FxDraw.Number(row[2]) else nil
			if x and seconds then
				strip(x, width, seconds, (index - 1) * STRIP_STAGGER, 1 + (index - 1) * STRIP_PITCH_STEP)
			end
		end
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
