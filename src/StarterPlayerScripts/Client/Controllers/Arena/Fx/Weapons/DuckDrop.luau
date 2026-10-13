--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local FxArena = require("../FxArena")
local FxCamera = require("../FxCamera")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local DUCK_MODEL = "DuckDrop"
local DUCK_SIZE = 1.3
local DUCK_YELLOW = Color3.fromRGB(255, 222, 40)
local CANOPY_WIDTH = 2.8
local CANOPY_HEIGHT = 2.1
local CORD_WIDTH = 0.08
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
	{ size = 4.4, color = Color3.fromRGB(255, 140, 30) },
	{ size = 3.1, color = Color3.fromRGB(255, 255, 255) },
	{ size = 1.6, color = Color3.fromRGB(255, 200, 30) },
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
	duck:PivotTo(CFrame.new())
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
	model.WorldPivot = CFrame.new()
	return model
end

local function fadeAway(parts: { BasePart })
	for _, part in parts do
		if part.Parent then
			FxArena.Tween(part, TARGET_FADE_SECONDS, { Transparency = 1, Size = part.Size * 0.6 })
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
		spin = 0,
		trail = false,
		emitters = false,
	}
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Drop" then
		return nil
	end
	local phase = info.variant or 0
	local opened = false
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if not opened then
				opened = true
				FxSound.Cue(WEAPON_ID, "Chute", position, 1 + phase * CHUTE_PITCH_STEP)
			end
			if body then
				body:PivotTo(CFrame.new(position) * CFrame.Angles(0, 0, math.sin(elapsed * SWAY_SPEED + phase) * SWAY))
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
		FxDraw.Spray(FxDraw.At(x, y), SPLASH_DROPS, SPLASH_COLORS, SPLASH_SPEED, false, 1)
	end
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.marks ~= nil
end

return Kit
