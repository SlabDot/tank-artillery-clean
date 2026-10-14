--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxCamera = require("../FxCamera")
local FxBits = require("../FxBits")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local DUCK_MODEL = "DuckDrop"
local DUCK_SIZE = 4
local DUCK_SCALE = 2.2
local DUCK_YELLOW = Color3.fromRGB(255, 222, 40)
local CANOPY_WIDTH = 8.5
local CANOPY_HEIGHT = 6.4
local CORD_WIDTH = 0.22
local CANOPY_COLORS = {
	Color3.fromRGB(255, 96, 96),
	Color3.fromRGB(90, 190, 255),
	Color3.fromRGB(120, 220, 110),
	Color3.fromRGB(255, 160, 60),
	Color3.fromRGB(200, 130, 255),
}
local SWAY = 0.18
local SWAY_SPEED = 3
local TARGET_RINGS = {
	{ size = 8, color = Color3.fromRGB(255, 140, 30) },
	{ size = 5.6, color = Color3.fromRGB(255, 255, 255) },
	{ size = 2.9, color = Color3.fromRGB(255, 200, 30) },
}
local TARGET_POP_SECONDS = 0.25
local TARGET_FADE_SECONDS = 0.2
local TARGET_STAGGER = 0.08
local SPLASH_DROPS = 10
local SPLASH_SPEED = 26
local SPLASH_COLORS = { DUCK_YELLOW, Color3.fromRGB(255, 250, 200), Color3.fromRGB(255, 170, 40) }
local WHITE = Color3.new(1, 1, 1)
local WEAPON_ID = "DuckDrop"
local RING_PITCH_STEP = 0.08
local CHUTE_PITCH_STEP = 0.06
local BREATHE_SPEED = 5
local BREATHE = 0.1
-- Every so often a duck gives a startled flap: a little hop, a wiggle and a couple of loose feathers.
local FLAP_EVERY = 0.9
local FLAP_SECONDS = 0.2
local FLAP_HOP = 1.5
local FLAP_ANGLE = math.rad(22)
local FLAP_FEATHERS = 2
local FEATHER_SIZE = Vector3.new(0.9, 1.8, 0.45)
local FEATHER_COLORS = { DUCK_YELLOW, Color3.fromRGB(255, 244, 200) }
local CANOPY_FALL_SECONDS = 0.5
local CANOPY_REST_SECONDS = 0.6
local CANOPY_FADE = 0.3
local SQUEAK_STARS = 4

-- The camera holds wide over the marked spots until the last drop lands, so the whole strike reads at once.
local FRAME_WIDTH = 170
local FRAME_PAD = 60
-- The view centres halfway up the drop and is at least FRAME_TALL times the drop height wide, so the ducks stay in
-- view from the top, even in the lobby preview's short, wide window.
local FRAME_LIFT = 0.5
local FRAME_TALL = 3.6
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
	local drop = WeaponConfig.Weapons.DuckDrop.tune.height
	local width = math.max(FRAME_WIDTH, high - low + FRAME_PAD, drop * FRAME_TALL)
	FxCamera.Frame(FxDraw.At(centre, ground + drop * FRAME_LIFT), width, lastAt + FRAME_TAIL)
end

local function duckInto(model: Model)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local models = assets and assets:FindFirstChild("WeaponModels")
	local source = models and models:FindFirstChild(DUCK_MODEL)
	if not source or not source:IsA("Model") then
		SceneryParts.Ball("Duck", DUCK_SIZE, DUCK_YELLOW, Vector3.zero, model)
		return
	end
	local duck = source:Clone()
	local extents = duck:GetExtentsSize()
	duck:ScaleTo(DUCK_SIZE / math.max(extents.X, extents.Y, extents.Z, 0.1))
	ArenaScale.Fit(duck)
	duck:PivotTo(ArenaScale.OutFrame(CFrame.new()))
	duck.Parent = model
end

-- A small rubber duck hanging under a striped canopy; the pivot is the duck, where the server's path runs.
local function parachuteDuck(variant: number?): Model
	local model = Instance.new("Model")
	model.Name = "ParachuteDuck"
	duckInto(model)
	local color = CANOPY_COLORS[((variant or 1) - 1) % #CANOPY_COLORS + 1]
	local canopySize = Vector3.new(CANOPY_WIDTH, CANOPY_WIDTH * 0.42, CANOPY_WIDTH * 0.6)
	SceneryParts.Blob("Canopy", canopySize, color, CFrame.new(0, CANOPY_HEIGHT, 0), model)
	local band = Vector3.new(CANOPY_WIDTH * 0.5, CANOPY_WIDTH * 0.44, CANOPY_WIDTH * 0.62)
	SceneryParts.Blob("Stripe", band, WHITE, CFrame.new(0, CANOPY_HEIGHT, 0), model)
	local harness = Vector3.new(0, DUCK_SIZE * 0.3, 0)
	for _, side in { -1, 1 } do
		local top = Vector3.new(side * CANOPY_WIDTH * 0.45, CANOPY_HEIGHT - CANOPY_WIDTH * 0.1, 0)
		local length = (top - harness).Magnitude
		local cframe = CFrame.lookAt((top + harness) / 2, top)
		SceneryParts.Part("Cord", Vector3.new(CORD_WIDTH, CORD_WIDTH, length), WHITE, cframe, model)
	end
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	return model
end

local function fadeAway(parts: { BasePart })
	for _, part in parts do
		if part.Parent then
			FxArena.Tween(part, TARGET_FADE_SECONDS, { Transparency = 1, Size = ArenaScale.Unvector(part.Size) * 0.6 })
			task.delay(TARGET_FADE_SECONDS + 0.05, part.Destroy, part)
		end
	end
end

-- A bullseye standing on the ground facing the camera, from the marker's landing until its duck arrives.
local function target(x: number, seconds: number, delay: number, pitch: number)
	FxDraw.Later(delay, function()
		local container = FxDraw.Folder()
		if not container then
			return
		end
		local outer = TARGET_RINGS[1].size
		local base = FxDraw.At(x, Terrain.HeightAt(FxArena.heights, x) + outer / 2)
		FxSound.Cue(WEAPON_ID, "Target", base, pitch)
		local facingCamera = CFrame.new(base) * CFrame.Angles(0, math.pi / 2, 0)
		local parts: { BasePart } = {}
		for index, ring in TARGET_RINGS do
			local cframe = facingCamera * CFrame.new(-index * 0.05, 0, 0)
			local part = SceneryParts.Part("DuckTarget", Vector3.new(0.1, 0.1, 0.1), ring.color, cframe, container, {
				material = Enum.Material.SmoothPlastic,
				shape = Enum.PartType.Cylinder,
				transparency = 0.15,
			})
			local full = Vector3.new(0.1, ring.size, ring.size)
			FxArena.Tween(part, TARGET_POP_SECONDS, { Size = full }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			table.insert(parts, part)
		end
		task.delay(math.max(FxArena.Real(seconds - delay), TARGET_POP_SECONDS), fadeAway, parts)
	end)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind ~= "Drop" then
		return nil
	end
	local variant = info.variant
	return {
		build = function(): Model
			return parachuteDuck(variant)
		end,
		-- The whole parachute is fitted to this many shell widths: about 15 studs tall, so the duck reads on the
		-- wide strike camera.
		scale = DUCK_SCALE,
		spin = 0,
		trail = false,
		emitters = false,
	}
end

local function shed(position: Vector3)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(FLAP_FEATHERS) do
		FxBits.Spawn({
			position = position,
			velocity = Vector3.new(rng:NextNumber(-6, 6), rng:NextNumber(2, 6), 0),
			size = FEATHER_SIZE,
			color = FxArena.Pick(FEATHER_COLORS),
			life = rng:NextNumber(0.8, 1.2),
			gravity = 8,
			neon = false,
			grounded = true,
		})
	end
end

-- The empty canopy drifts down after its duck splashes and lies crumpled on the ground for a moment.
local function dropCanopy(top: Vector3, size: Vector3, color: Color3)
	local x = top.X - FxArena.origin.X
	local ground = FxDraw.At(x, Terrain.HeightAt(FxArena.heights, x) + 0.3)
	local seconds = CANOPY_FALL_SECONDS + CANOPY_REST_SECONDS
	local canopy = FxKitArt.Piece("SpentCanopy", size, color, CFrame.new(top), seconds)
	if not canopy then
		return
	end
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = canopy
	local flat = Vector3.new(size.X * 1.3, size.Y * 0.3, size.Z)
	FxArena.Tween(canopy, CANOPY_FALL_SECONDS, { CFrame = CFrame.new(ground) * CFrame.Angles(0, 0, 0.3), Size = flat })
	FxArena.Tween(canopy, CANOPY_FADE, { Transparency = 1 }, nil, nil, seconds - CANOPY_FADE)
end

type Puff = { part: BasePart, offset: CFrame, size: Vector3 }

local function canopyParts(body: Model): { Puff }
	local pivot = body:GetPivot()
	local parts = {}
	for _, name in { "Canopy", "Stripe" } do
		local part = body:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			table.insert(parts, { part = part, offset = pivot:ToObjectSpace(part.CFrame), size = part.Size })
		end
	end
	return parts
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Drop" then
		return nil
	end
	local phase = info.variant or 0
	local opened = false
	local puffs: { Puff }? = nil
	local nextFlap = FLAP_EVERY * (0.4 + (phase % 3) * 0.25)
	local flappedAt = -math.huge
	local canopyTop: Vector3? = nil
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if not opened then
				opened = true
				FxSound.Cue(WEAPON_ID, "Chute", position, 1 + phase * CHUTE_PITCH_STEP)
			end
			if elapsed >= nextFlap then
				nextFlap = elapsed + FLAP_EVERY
				flappedAt = elapsed
				shed(position)
				FxSound.Cue(WEAPON_ID, "Flap", position, 1 + phase * CHUTE_PITCH_STEP)
			end
			if not body then
				return
			end
			local since = (elapsed - flappedAt) / FLAP_SECONDS
			local flap = if since < 1 then math.sin(since * math.pi) else 0
			local sway = math.sin(elapsed * SWAY_SPEED + phase) * SWAY
			local wiggle = math.sin(since * math.pi * 4) * FLAP_ANGLE * flap
			local pivot = CFrame.new(position + Vector3.new(0, FLAP_HOP * flap, 0)) * CFrame.Angles(0, 0, sway + wiggle)
			pivot = ArenaScale.OutFrame(pivot)
			body:PivotTo(pivot)
			puffs = puffs or canopyParts(body)
			local breathe = math.sin(elapsed * BREATHE_SPEED + phase) * BREATHE
			for _, puff in puffs :: { Puff } do
				puff.part.Size = puff.size * Vector3.new(1 + breathe, 1 - breathe, 1 + breathe)
				puff.part.CFrame = pivot * puff.offset
			end
			local first = (puffs :: { Puff })[1]
			canopyTop = if first then ArenaScale.In(first.part.Position) else nil
		end,
		Finish = function()
			local first = if puffs then puffs[1] else nil
			if first and canopyTop then
				dropCanopy(canopyTop, ArenaScale.Unvector(first.part.Size), first.part.Color)
			end
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = data.fx
	local marks = if type(fx) == "table" then fx.marks else nil
	if type(marks) == "table" then
		frameMarks(marks)
		local mx, my = FxDraw.Number(data.x), FxDraw.Number(data.y)
		if mx and my then
			FxSound.Cue(WEAPON_ID, "Marker", FxDraw.At(mx, my))
		end
		for index, row in marks do
			local x = if type(row) == "table" then FxDraw.Number(row[1]) else nil
			local seconds = if type(row) == "table" then FxDraw.Number(row[2]) else nil
			if x and seconds then
				target(x, seconds, (index - 1) * TARGET_STAGGER, 1 + (index - 1) * RING_PITCH_STEP)
			end
		end
		return
	end
	local x, y = FxDraw.Number(data.x), FxDraw.Number(data.y)
	if x and y then
		local at = FxDraw.At(x, y)
		FxSound.Cue(WEAPON_ID, "Squeak", at, FxArena.rng:NextNumber(0.95, 1.15))
		FxDraw.Spray(at, SPLASH_DROPS, SPLASH_COLORS, SPLASH_SPEED, false, 1)
		FxKitArt.Stars(at + Vector3.new(0, 1.5, 0), SQUEAK_STARS, { WHITE, DUCK_YELLOW }, 0.6, 4, 0.25)
	end
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.marks ~= nil
end

return Kit
