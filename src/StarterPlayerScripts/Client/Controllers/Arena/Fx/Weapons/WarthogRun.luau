--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local FxArena = require(script.Parent.Parent.FxArena)
local FxDraw = require(script.Parent.Parent.FxDraw)
local FxKitTypes = require(script.Parent.Parent.FxKitTypes)
local FxSound = require(script.Parent.Parent.FxSound)
local SceneryParts = require(script.Parent.Parent.SceneryParts)

local OLIVE = Color3.fromRGB(92, 104, 64)
local GUNMETAL = Color3.fromRGB(58, 62, 68)
local FLARE_RED = Color3.fromRGB(255, 60, 40)
local SHELL_LENGTH = 2.2
local SHELL_WIDTH = 0.8
local LASER_HEIGHT = 40
local LASER_WIDTH = 0.25
local LASER_FADE_SECONDS = 0.15
local WEAPON_ID = "WarthogRun"
-- The lock beeps step across the lasers so they read as a sweep instead of one chord.
local LOCK_GAP = 0.1
local LOCK_PITCH_STEP = 0.06

local Kit: FxKitTypes.Kit = {}

-- An olive bomb with a dark nose and tail fin; NoseAngle 0 makes it fly nose-first along its path.
local function bomb(): Model
	local model = Instance.new("Model")
	model.Name = "WarthogShell"
	SceneryParts.Part("Casing", Vector3.new(SHELL_LENGTH, SHELL_WIDTH, SHELL_WIDTH), OLIVE, CFrame.new(), model, {
		shape = Enum.PartType.Cylinder,
	})
	SceneryParts.Ball("Nose", SHELL_WIDTH, GUNMETAL, Vector3.new(SHELL_LENGTH / 2, 0, 0), model)
	local fin = Vector3.new(SHELL_WIDTH * 0.6, SHELL_WIDTH * 1.8, SHELL_WIDTH * 0.15)
	SceneryParts.Part("Fin", fin, GUNMETAL, CFrame.new(-SHELL_LENGTH / 2, 0, 0), model)
	model.WorldPivot = CFrame.new()
	model:SetAttribute("NoseAngle", 0)
	return model
end

-- A red targeting laser over each spot the run will hit, until the shell gets there.
local function laser(x: number, seconds: number, index: number)
	local container = FxDraw.Folder()
	if not container then
		return
	end
	local surface = Terrain.HeightAt(FxArena.heights, x)
	local ground = FxDraw.At(x, surface)
	FxDraw.Later((index - 1) * LOCK_GAP, function()
		FxSound.Cue(WEAPON_ID, "Lock", ground, 1 + (index - 1) * LOCK_PITCH_STEP)
	end)
	local beam = SceneryParts.Part(
		"WarthogLaser",
		Vector3.new(LASER_WIDTH, LASER_HEIGHT, LASER_WIDTH),
		FLARE_RED,
		CFrame.new(FxDraw.At(x, surface + LASER_HEIGHT / 2)),
		container,
		{ material = Enum.Material.Neon, transparency = 0.45 }
	)
	FxDraw.Later(math.max(seconds, 0), function()
		FxArena.Tween(beam, LASER_FADE_SECONDS, { Transparency = 1 })
	end)
	task.delay(math.max(seconds, 0) + LASER_FADE_SECONDS + 0.05, beam.Destroy, beam)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Drop" then
		return { build = bomb, trailColor = FLARE_RED }
	end
	return { trailColor = FLARE_RED }
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = data.fx
	local marks = if type(fx) == "table" then fx.marks else nil
	if type(marks) ~= "table" then
		return
	end
	for index, row in marks do
		local x = if type(row) == "table" then FxDraw.Number(row[1]) else nil
		local seconds = if type(row) == "table" then FxDraw.Number(row[2]) else nil
		if x and seconds then
			laser(x, seconds, index)
		end
	end
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.marks ~= nil
end

return Kit
