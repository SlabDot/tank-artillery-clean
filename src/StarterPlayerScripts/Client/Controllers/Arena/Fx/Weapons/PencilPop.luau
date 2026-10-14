--!strict
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local FxKitArt = require("../FxKitArt")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local GRAPHITE = Color3.fromRGB(62, 62, 70)
local WHITE = Color3.new(1, 1, 1)
local SHAVINGS = { Color3.fromRGB(255, 214, 60), Color3.fromRGB(236, 190, 120), Color3.fromRGB(255, 150, 170) }
local ERASER_PINK = Color3.fromRGB(255, 150, 170)
local SLEEVE = Color3.fromRGB(90, 150, 230)
local CRUMBS = { ERASER_PINK, Color3.fromRGB(255, 190, 200), Color3.fromRGB(220, 120, 140) }
local FLASH_SECONDS = 0.25
local DOT_SECONDS = 2.5
local THIN = 0.3
local SCRIBBLE = { color = GRAPHITE, width = 0.25, lifetime = 0.9, wobble = 0.35, wobbleSpeed = 34 }
local SHARPEN_SHAVINGS = 5
-- After the hit an eraser scrubs back along the end of the line, shedding pink crumbs.
local PATH_EVERY = 0.03
local PATH_KEEP = 14
local ERASER_DELAY = 0.2
local ERASER_SECONDS = 0.5
local ERASER_SCRUB_SPEED = 45
local ERASER_SCRUB_ANGLE = math.rad(18)
local ERASER_CRUMB_EVERY = 0.12
local ERASER_FADE = 0.15

local Kit: FxKitTypes.Kit = {}

function Kit.Look(): FxKitTypes.Look?
	return { trail = false }
end

local function eraserModel(): Model
	local model = Instance.new("Model")
	model.Name = "Eraser"
	SceneryParts.Part("Rubber", Vector3.new(1.6, 0.9, 0.8), ERASER_PINK, CFrame.new(0, -0.2, 0), model)
	SceneryParts.Part("Sleeve", Vector3.new(1.65, 0.6, 0.85), SLEEVE, CFrame.new(0, 0.45, 0), model)
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	return model
end

local function erase(path: { Vector3 })
	local folder = FxDraw.Folder()
	if not folder or #path < 2 then
		return
	end
	local model = eraserModel()
	model.Parent = folder
	FxSound.Cue("PencilPop", "Erase", path[#path])
	local nextCrumb = 0
	FxKitArt.Fly(model, ERASER_SECONDS, function(t: number): CFrame
		local along = 1 + (#path - 1) * (1 - t)
		local low = math.clamp(math.floor(along), 1, #path)
		local high = math.min(low + 1, #path)
		local point = path[low]:Lerp(path[high], along - low)
		if t >= nextCrumb and t < 1 then
			nextCrumb = t + ERASER_CRUMB_EVERY
			FxDraw.Spray(point, 2, CRUMBS, 8, false, 0.7)
		end
		local scrub = math.sin(t * ERASER_SCRUB_SPEED) * ERASER_SCRUB_ANGLE
		return CFrame.new(point + Vector3.new(0, 0.4, 0)) * CFrame.Angles(0, 0, scrub)
	end)
	FxKitArt.FadeModel(model, ERASER_SECONDS + ERASER_FADE)
	task.delay(FxArena.Real(ERASER_SECONDS + ERASER_FADE) + 0.1, model.Destroy, model)
end

-- The pencil scribbles its line, sheds a curl of shavings as it leaves the barrel, and an eraser tidies up after.
function Kit.Ride(): FxKitTypes.Rider?
	local path: { Vector3 } = {}
	local nextAt = 0
	local own: FxKitTypes.Rider = {
		Step = function(elapsed: number, position: Vector3)
			if #path == 0 then
				FxDraw.Spray(position, SHARPEN_SHAVINGS, SHAVINGS, 10, false, 0.8)
			end
			if elapsed < nextAt and #path > 0 then
				return
			end
			nextAt = elapsed + PATH_EVERY
			table.insert(path, position + Vector3.new(0, 0, FxDraw.FrontZ))
			if #path > PATH_KEEP then
				table.remove(path, 1)
			end
		end,
		Finish = function(position: Vector3)
			table.insert(path, position + Vector3.new(0, 0, FxDraw.FrontZ))
			FxDraw.Later(ERASER_DELAY, function()
				erase(path)
			end)
		end,
	}
	return FxKitArt.Combine(FxKitArt.Streak(SCRIBBLE), own)
end

function Kit.Quiet(): boolean
	return true
end

local function cross(center: Vector3, length: number)
	for _, turn in { 0, math.pi / 2 } do
		local size = Vector3.new(length, length * 0.16, THIN)
		local bar = FxDraw.Neon("Cross", size * 0.4, WHITE, CFrame.new(center) * CFrame.Angles(0, 0, turn), FLASH_SECONDS)
		if bar then
			FxArena.Tween(bar, FLASH_SECONDS, { Size = size, Transparency = 1 })
		end
	end
end

-- No fireball: a white cross flash, a graphite dot left on the spot and a few shavings.
function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	cross(center, radius * 1.6)
	FxSound.Cue(data.weaponId, "Ding", center)
	FxSound.Cue(data.weaponId, "Scratch", center)
	local dotSize = Vector3.new(radius * 0.3, radius * 0.3, THIN)
	local dot = FxKitArt.Piece("Graphite", dotSize, GRAPHITE, CFrame.new(center), DOT_SECONDS)
	if dot then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = dot
		FxArena.Tween(dot, 0.6, { Transparency = 1 }, nil, nil, DOT_SECONDS - 0.6)
	end
	FxDraw.Spray(center, 9, SHAVINGS, radius * 3, false, 1.1)
end

return Kit
