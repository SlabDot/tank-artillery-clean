--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Match.Terrain)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxCamera = require(script.Parent.Parent:WaitForChild("FxCamera"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitArt = require(script.Parent.Parent:WaitForChild("FxKitArt"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local FxVfx = require(script.Parent.Parent:WaitForChild("FxVfx"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

local FLARE_RED = Color3.fromRGB(255, 60, 40)
local FLARE_HOT = Color3.fromRGB(255, 190, 160)
local FLARE_CASING = Color3.fromRGB(150, 24, 24)
local EXHAUST = Color3.fromRGB(255, 170, 60)
local BOMB_SMOKE = Color3.fromRGB(120, 116, 110)
local FLARE_LENGTH = 1.6
local FLARE_WIDTH = 0.6
local PLANE_MODEL = "WarthogRun"
local PLANE_STUDS = 28
-- The jet enters this far before the drop spot and crosses it as the bombs release.
local RUN_IN = 90
local RUN_OUT = 130
local CRUISE_ABOVE_DROPS = 8
local DIVE = 4
local FRAME_WIDTH = 170
local FRAME_LIFT = 24
local BOMB_SMOKE_EVERY = 0.05
local LASER_HEIGHT = 40
local LASER_WIDTH = 0.25
local LASER_FADE_SECONDS = 0.15
local WEAPON_ID = "WarthogRun"
-- The lock beeps step across the lasers so they read as a sweep instead of one chord.
local LOCK_GAP = 0.1
local LOCK_PITCH_STEP = 0.06

local Kit: FxKitTypes.Kit = {}

local TUNE = WeaponConfig.Weapons.WarthogRun.tune

-- A red signal flare: a dark casing with a burning tip; NoseAngle 0 makes it fly tip-first.
local function flare(): Model
	local model = Instance.new("Model")
	model.Name = "WarthogFlare"
	SceneryParts.Part("Casing", Vector3.new(FLARE_LENGTH, FLARE_WIDTH, FLARE_WIDTH), FLARE_CASING, CFrame.new(), model, {
		shape = Enum.PartType.Cylinder,
	})
	SceneryParts.Ball("Tip", FLARE_WIDTH * 1.2, FLARE_RED, Vector3.new(FLARE_LENGTH / 2, 0, 0), model, {
		material = Enum.Material.Neon,
	})
	model.WorldPivot = CFrame.new()
	model:SetAttribute("NoseAngle", 0)
	return model
end

-- The flare stands burning where it landed (the authored Assets/WeaponFx/WarthogFlare) until the bombs arrive; with
-- effects turned down it is a plain glow.
local function plantFlare(position: Vector3, seconds: number)
	local burning = FxVfx.Hold("WarthogFlare", CFrame.new(position))
	if burning then
		FxDraw.Later(seconds, function()
			FxVfx.Release(burning)
		end)
		return
	end
	local tip = FxKitArt.Piece("FlareGlow", Vector3.one * FLARE_WIDTH * 1.6, FLARE_HOT, CFrame.new(position), seconds, {
		material = Enum.Material.Neon,
		shape = Enum.PartType.Ball,
	})
	if tip then
		FxArena.Tween(tip, 0.25, { Size = Vector3.one * FLARE_WIDTH * 2.4, Color = FLARE_RED })
		FxArena.Tween(tip, 0.3, { Transparency = 1 }, nil, nil, math.max(0, FxArena.Real(seconds) - 0.3))
	end
end

-- The jet's strafing run: in low from the shooter's side, over the flare as the bombs drop, and away.
local function strafe(landing: Vector3, dir: number, level: number?)
	local arena = landing - FxArena.origin
	local surface = Terrain.HeightAt(FxArena.heights, arena.X)
	local release = TUNE.delay
	local cruise = surface + TUNE.height + CRUISE_ABOVE_DROPS
	local fall = FxKitArt.FallSeconds(TUNE.height)
	local total = release * (RUN_IN + RUN_OUT) / RUN_IN
	FxCamera.Frame(FxDraw.At(arena.X, surface + FRAME_LIFT), FRAME_WIDTH, release + fall + 0.6)
	local plane = FxKitArt.Prop(PLANE_MODEL, PLANE_STUDS, level, total)
	if not plane then
		return
	end
	local facing = CFrame.Angles(0, if dir < 0 then math.pi else 0, 0)
	local share = RUN_IN / (RUN_IN + RUN_OUT)
	FxKitArt.Fly(plane, total, function(t: number): CFrame
		local x = arena.X + dir * ((RUN_IN + RUN_OUT) * t - RUN_IN)
		local dip = math.sin(math.clamp(t / share, 0, 2) * math.pi / 2) * DIVE
		return CFrame.new(FxArena.World(x, cruise - dip, -2)) * facing
	end)
	FxDraw.Later(release * 0.5, function()
		FxSound.Cue(WEAPON_ID, "Flyby", plane:GetPivot().Position)
	end)
	FxDraw.Later(release, function()
		local at = plane:GetPivot().Position
		FxSound.Cue(WEAPON_ID, "Release", at)
		FxDraw.Spray(at, 8, { EXHAUST, FLARE_HOT }, 18, true, 0.4)
		FxCamera.Shake(1.2)
	end)
end

local function markerRider(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local first, last = info.samples[1], info.samples[#info.samples]
	local dir = if last[1] >= first[1] then 1 else -1
	return FxKitArt.Combine(FxKitArt.Sparks({ FLARE_RED, FLARE_HOT }, 0.03, 6, 0.4), {
		Finish = function(position: Vector3)
			FxSound.Cue(WEAPON_ID, "Flare", position)
			plantFlare(position, TUNE.delay + FxKitArt.FallSeconds(TUNE.height))
			strafe(position, dir, info.level)
		end,
	}) :: FxKitTypes.Rider
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Marker" then
		return markerRider(info)
	end
	if info.kind == "Drop" then
		return FxKitArt.Every(BOMB_SMOKE_EVERY, function(position: Vector3)
			FxKitArt.Puff(position, 1, BOMB_SMOKE, 0.4)
		end)
	end
	return nil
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
	if info.kind == "Marker" then
		return { build = flare, trailColor = FLARE_RED }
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
