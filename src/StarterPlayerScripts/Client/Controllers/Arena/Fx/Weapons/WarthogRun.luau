--!strict

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxCamera = require("../FxCamera")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local FxVfx = require("../FxVfx")
local SceneryParts = require("../SceneryParts")

local FLARE_RED = Color3.fromRGB(255, 60, 40)
local FLARE_HOT = Color3.fromRGB(255, 190, 160)
local FLARE_CASING = Color3.fromRGB(150, 24, 24)
local EXHAUST = Color3.fromRGB(255, 170, 60)
local BOMB_SMOKE = Color3.fromRGB(120, 116, 110)
local FLARE_LENGTH = 1.6
local FLARE_WIDTH = 0.6
local PLANE_MODEL = "WarthogRun"
local PLANE_STUDS = 38
-- The jet swoops in from this far before the first drop spot, slowing to its run speed as it gets there.
local RUN_IN = 110
local RUN_SPEED_FALLBACK = 60
local CRUISE_ABOVE_DROPS = 8
local DIVE_IN = 14
local NOSE_DOWN = math.rad(10)
local EXIT_SECONDS = 1
local EXIT_ACCEL = 160
local EXIT_CLIMB = 30
local NOSE_UP = math.rad(22)
local FLYBY_LEAD = 0.6
local FRAME_WIDTH = 170
local FRAME_PAD = 110
-- The framed view is centred this far up the jet's height above the ground, so the jet and the ground both show.
local FRAME_LIFT = 0.5
-- The framed width is at least this many times the jet's height, so the jet stays in view even in the lobby
-- preview's short, wide window.
local FRAME_TALL = 3.6
local FRAME_TAIL = 0.6
local BOMB_SMOKE_EVERY = 0.05
local RELEASE_SHAKE = 0.6
local RELEASE_PITCH_STEP = 0.05
local LASER_HEIGHT = 40
local LASER_WIDTH = 0.25
local LASER_FADE_SECONDS = 0.15
local WEAPON_ID = "WarthogRun"
-- The lock beeps step across the lasers in run order so they read as a sweep instead of one chord.
local LOCK_GAP = 0.1
local LOCK_PITCH_STEP = 0.06
local BLAST_DIRT = { Color3.fromRGB(122, 84, 52), Color3.fromRGB(96, 66, 42), BOMB_SMOKE }
-- Each release comes with a gun burst: tracers from the jet's nose stitching the ground around the drop spot.
local TRACER = Color3.fromRGB(255, 226, 120)
local TRACERS = 4
local TRACER_GAP = 0.04
local TRACER_SPREAD = 4
local TRACER_WIDTH = 0.35
local TRACER_SECONDS = 0.12

type Mark = { x: number, seconds: number }

local Kit: FxKitTypes.Kit = {}

local TUNE = WeaponConfig.Weapons.WarthogRun.tune

-- A red signal flare: a dark casing with a burning tip; NoseAngle 0 makes it fly tip-first.
local function flare(): Model
	local model = Instance.new("Model")
	model.Name = "WarthogFlare"
	SceneryParts.Part("Casing", Vector3.new(FLARE_LENGTH, FLARE_WIDTH, FLARE_WIDTH), FLARE_CASING, CFrame.new(), model, {
		shape = Enum.PartType.Cylinder,
	})
	SceneryParts.Ball("Tip", FLARE_WIDTH * 1.2, FLARE_RED, Vector3.new(FLARE_LENGTH / 2, 0, 0), model)
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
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
		material = Enum.Material.SmoothPlastic,
		shape = Enum.PartType.Ball,
	})
	if tip then
		FxArena.Tween(tip, 0.25, { Size = Vector3.one * FLARE_WIDTH * 2.4, Color = FLARE_RED })
		FxArena.Tween(tip, 0.3, { Transparency = 1 }, nil, nil, math.max(0, FxArena.Real(seconds) - 0.3))
	end
end

-- The direction each shooter's flare flew, so a run over a single spot still comes in from the shooter's side, and
-- the weapon level its jet is drawn at; the marks blast carries neither.
local runDirs: { [number]: number } = {}
local runLevels: { [number]: number? } = {}

local function releaseSeconds(): number
	return TUNE.delay + (TUNE.count - 1) * (TUNE.dropGap or 0)
end

-- Where the jet is `t` seconds into its run: a decelerating dive onto the first spot, level over the spots at run
-- speed (crossing each one as its bomb drops), then an accelerating climb away.
local function runPath(first: Mark, dir: number, speed: number, cruise: number, inAt: number, outAt: number)
	local approachSpeed = if inAt > 0 then math.max(speed, 2 * RUN_IN / inAt - speed) else speed
	return function(t: number): (number, number, number)
		if t < inAt then
			local u = t - inAt
			local accel = (speed - approachSpeed) / inAt
			local behind = speed * u + 0.5 * accel * u * u
			local dive = (1 - t / inAt) ^ 2
			return first.x + dir * behind, cruise + DIVE_IN * dive, -NOSE_DOWN * dive
		end
		if t <= outAt then
			return first.x + dir * speed * (t - inAt), cruise, 0
		end
		local u = t - outAt
		local x = first.x + dir * (speed * (outAt - inAt) + speed * u + 0.5 * EXIT_ACCEL * u * u)
		local climb = math.clamp(u / EXIT_SECONDS, 0, 1)
		return x, cruise + EXIT_CLIMB * climb * climb, NOSE_UP * climb
	end
end

local function gunBurst(plane: Model?, x: number)
	local rng = FxArena.rng
	for shot = 1, TRACERS do
		FxDraw.Later((shot - 1) * TRACER_GAP, function()
			if not plane or not plane.Parent then
				return
			end
			local hitX = x + rng:NextNumber(-TRACER_SPREAD, TRACER_SPREAD)
			local from = ArenaScale.In(plane:GetPivot().Position)
			local to = FxDraw.At(hitX, Terrain.HeightAt(FxArena.heights, hitX))
			local tracer = FxKitArt.Piece("Tracer", Vector3.one, TRACER, CFrame.new(from), TRACER_SECONDS * 2, {
				material = Enum.Material.SmoothPlastic,
			})
			if tracer then
				tracer.Size = ArenaScale.Vector(Vector3.new(TRACER_WIDTH, TRACER_WIDTH, (to - from).Magnitude))
				tracer.CFrame = ArenaScale.OutFrame(CFrame.lookAt((from + to) / 2, to))
				FxArena.Tween(tracer, TRACER_SECONDS, { Transparency = 1 })
			end
			FxDraw.Spray(to, 3, BLAST_DIRT, 16, false, 0.3)
			FxSound.Cue(WEAPON_ID, "Guns", to, rng:NextNumber(0.9, 1.1))
		end)
	end
end

local function release(plane: Model?, spot: Vector3, index: number, x: number)
	local at = if plane and plane.Parent then ArenaScale.In(plane:GetPivot().Position) else spot
	FxSound.Cue(WEAPON_ID, "Release", at, 1 + (index - 1) * RELEASE_PITCH_STEP)
	FxDraw.Spray(at, 5, { EXHAUST, FLARE_HOT }, 14, true, 0.3)
	FxKitArt.Puff(at, 2, BOMB_SMOKE, 0.6)
	FxCamera.Shake(RELEASE_SHAKE)
	gunBurst(plane, x)
end

-- The jet's strafing run over the marked spots, in the order the server drops them (`marks` sorted by landing).
local function strafe(marks: { Mark }, userId: number)
	local fall = FxKitArt.FallSeconds(TUNE.height)
	local first, last = marks[1], marks[#marks]
	local inAt, outAt = math.max(0, first.seconds - fall), math.max(0, last.seconds - fall)
	local gap = last.x - first.x
	local dir = if math.abs(gap) > 0.5 then math.sign(gap) else runDirs[userId] or 1
	local speed = if outAt - inAt > 0.05 then math.abs(gap) / (outAt - inAt) else RUN_SPEED_FALLBACK
	local lowest = math.huge
	for _, mark in marks do
		lowest = math.min(lowest, Terrain.HeightAt(FxArena.heights, mark.x))
	end
	local cruise = lowest + TUNE.height + CRUISE_ABOVE_DROPS
	local centre = (first.x + last.x) / 2
	local width = math.max(FRAME_WIDTH, math.abs(gap) + FRAME_PAD, (cruise - lowest) * FRAME_TALL)
	FxCamera.Frame(FxDraw.At(centre, lowest + (cruise - lowest) * FRAME_LIFT), width, last.seconds + FRAME_TAIL)
	local total = outAt + EXIT_SECONDS
	local plane = FxKitArt.Prop(PLANE_MODEL, PLANE_STUDS, runLevels[userId], total)
	for index, mark in marks do
		local spot = FxDraw.At(mark.x, cruise)
		FxDraw.Later(math.max(0, mark.seconds - fall), function()
			release(plane, spot, index, mark.x)
		end)
	end
	if not plane then
		return
	end
	local where = runPath(first, dir, speed, cruise, inAt, outAt)
	local facing = CFrame.Angles(0, if dir < 0 then math.pi else 0, 0)
	FxKitArt.Fly(plane, total, function(t: number): CFrame
		local x, y, pitch = where(t * total)
		return CFrame.new(FxArena.World(x, y, -2)) * facing * CFrame.Angles(0, 0, pitch)
	end)
	FxDraw.Later(math.max(0, inAt - FLYBY_LEAD), function()
		FxSound.Cue(WEAPON_ID, "Flyby", ArenaScale.In(plane:GetPivot().Position))
	end)
end

local function markerRider(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local first, last = info.samples[1], info.samples[#info.samples]
	runDirs[info.userId] = if last[1] >= first[1] then 1 else -1
	runLevels[info.userId] = info.level
	return FxKitArt.Combine(FxKitArt.Sparks({ FLARE_RED, FLARE_HOT }, 0.03, 6, 0.4), {
		Finish = function(position: Vector3)
			FxSound.Cue(WEAPON_ID, "Flare", position)
			plantFlare(position, releaseSeconds() + FxKitArt.FallSeconds(TUNE.height))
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
		{ transparency = 0.35 }
	)
	FxDraw.Later(math.max(seconds, 0), function()
		FxArena.Tween(beam, LASER_FADE_SECONDS, { Transparency = 1 })
	end)
	task.delay(FxArena.Real(math.max(seconds, 0)) + LASER_FADE_SECONDS + 0.05, beam.Destroy, beam)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Marker" then
		return { build = flare, trailColor = FLARE_RED }
	end
	return { trailColor = FLARE_RED }
end

local function readMarks(rows: { any }): { Mark }
	local marks: { Mark } = {}
	for _, row in rows do
		local x = if type(row) == "table" then FxDraw.Number(row[1]) else nil
		local seconds = if type(row) == "table" then FxDraw.Number(row[2]) else nil
		if x and seconds then
			table.insert(marks, { x = x, seconds = seconds })
		end
	end
	table.sort(marks, function(a: Mark, b: Mark): boolean
		return a.seconds < b.seconds
	end)
	return marks
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = data.fx
	local rows = if type(fx) == "table" then fx.marks else nil
	if type(rows) ~= "table" then
		local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
		if x and y and radius and radius > 0 then
			FxDraw.Ring(x, y, radius * 0.3, radius * 1.7, 0.45, EXHAUST)
			FxDraw.Spray(FxDraw.At(x, y), 10, BLAST_DIRT, 34, false, 1.1)
		end
		return
	end
	local marks = readMarks(rows)
	if #marks == 0 then
		return
	end
	for index, mark in marks do
		laser(mark.x, mark.seconds, index)
	end
	local userId = if type(data.userId) == "number" then data.userId else 0
	strafe(marks, userId)
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.marks ~= nil
end

return Kit
