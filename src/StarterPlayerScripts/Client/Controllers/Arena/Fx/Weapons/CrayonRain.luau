--!strict

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local FxArena = require("../FxArena")
local FxCamera = require("../FxCamera")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local SceneryParts = require("../SceneryParts")
local FxKitArt = require("../FxKitArt")
local FxSound = require("../FxSound")

local TUNE = WeaponConfig.Weapons.CrayonRain.tune
local BLUE = Color3.fromRGB(70, 140, 255)
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local CLOUD = Color3.fromRGB(150, 175, 230)
local RAINBOW = {
	Color3.fromRGB(255, 70, 70),
	Color3.fromRGB(255, 160, 50),
	Color3.fromRGB(255, 230, 60),
	Color3.fromRGB(90, 220, 90),
	Color3.fromRGB(70, 150, 255),
	Color3.fromRGB(170, 100, 255),
}
local STROKE = 0.45
local STROKE_STAGGER = 0.025
local STROKE_FADE = 0.35
local CIRCLE_LIFT = 1.5
local CIRCLE_RADIUS = 6
local CIRCLE_STROKES = 16
local CIRCLE_JITTER = 0.6
-- The scribbled cloud the crayons rain out of, sized to the shower's spread.
local CLOUD_LIFT = 0.72
local CLOUD_STROKES = 26
local CLOUD_PAD = 6
local CLOUD_TALL = 5
local CLOUD_BUMPS = 3
local CLOUD_BUMP = 0.22
local CRAYON_LINE_LIFETIME = 0.9
local SPLAT_SIZE = Vector3.new(4.5, 0.35, 2.2)
local SPLAT_SECONDS = 1.6
-- After a direct hit the camera opens up over the tank so the crayons can be seen coming down.
local FRAME_WIDTH = 120
local FRAME_TAIL = 0.5

local Kit: FxKitTypes.Kit = {}

local function rainbow(index: any): Color3
	return RAINBOW[if type(index) == "number" then (index - 1) % #RAINBOW + 1 else 1] or RAINBOW[1]
end

-- Points along +X, so it flies tip-first once tagged with a NoseAngle of 0.
local function crayon(color: Color3): Model
	local model = FxKitArt.Body("Crayon", function(model: Model): BasePart
		local cylinder = { shape = Enum.PartType.Cylinder }
		local stick = SceneryParts.Part("Stick", Vector3.new(2, 0.5, 0.5), color, CFrame.identity, model, cylinder)
		local band = CFrame.new(-0.2, 0, 0)
		SceneryParts.Part("Paper", Vector3.new(0.9, 0.56, 0.56), color:Lerp(BLACK, 0.3), band, model, cylinder)
		SceneryParts.Ball("Tip", 0.42, color, Vector3.new(1.05, 0, 0), model)
		return stick
	end)
	model:SetAttribute("NoseAngle", 0)
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Crayon" then
		local color = rainbow(info.variant)
		return {
			build = function(): Model
				return crayon(color)
			end,
			trailColor = color,
		}
	end
	return { trailColor = BLUE }
end

-- Each crayon draws its own wobbly line on the way down.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Crayon" then
		local whistled = false
		local whistle: FxKitTypes.Rider = {
			Step = function(_elapsed: number, position: Vector3)
				if not whistled then
					whistled = true
					FxSound.Cue(info.weaponId, "Whistle", position, 1 + ((info.variant or 1) - 1) * 0.06)
				end
			end,
		}
		local line = FxKitArt.Streak({
			color = rainbow(info.variant),
			width = 0.4,
			lifetime = CRAYON_LINE_LIFETIME,
			wobble = 0.35,
			wobbleSpeed = 34,
		})
		return FxKitArt.Combine(whistle, line)
	end
	return FxKitArt.Streak({ color = BLUE, width = 0.35, lifetime = 0.6, wobble = 0.9, wobbleSpeed = 28 })
end

-- One crayon stroke from `a` to `b`, drawn in after `delay` and rubbed out at `until`.
local function stroke(a: Vector3, b: Vector3, color: Color3, delay: number, untilSeconds: number)
	local length = (b - a).Magnitude
	if length < 1e-3 then
		return
	end
	local cframe = CFrame.lookAt((a + b) / 2, b)
	local size = Vector3.new(STROKE, STROKE, length + STROKE)
	local piece = FxKitArt.Piece("Scribble", size, color, cframe, untilSeconds + STROKE_FADE, {
		transparency = 1,
	})
	if piece then
		FxArena.Tween(piece, 0.05, { Transparency = 0 }, nil, nil, delay)
		FxArena.Tween(piece, STROKE_FADE, { Transparency = 1 }, nil, nil, math.max(untilSeconds, delay + 0.1))
	end
end

-- A teacher's circle round the tank that was hit, scribbled on in rainbow order.
local function circleTarget(x: number, y: number, seconds: number)
	local rng = FxArena.rng
	local count = FxArena.Count(CIRCLE_STROKES)
	local function at(index: number): Vector3
		local theta = math.pi * 2 * index / count + math.pi * 0.6
		local radius = CIRCLE_RADIUS + rng:NextNumber(-CIRCLE_JITTER, CIRCLE_JITTER)
		return FxDraw.At(x + math.cos(theta) * radius * 1.3, y + CIRCLE_LIFT + math.sin(theta) * radius)
	end
	local previous = at(0)
	for index = 1, count + 1 do
		local point = at(index)
		stroke(previous, point, rainbow(index), index * STROKE_STAGGER, seconds)
		previous = point
	end
end

-- A lumpy cloud outline scribbled high over the tank; the crayons fall out of it.
local function scribbleCloud(x: number, y: number, seconds: number)
	local count = FxArena.Count(CLOUD_STROKES)
	local wide = TUNE.spread + (TUNE.scatter or 0) + CLOUD_PAD
	local centre = Vector3.new(x, y + TUNE.height * CLOUD_LIFT, 0)
	local function at(index: number): Vector3
		local theta = math.pi * 2 * index / count
		local bump = 1 + CLOUD_BUMP * math.abs(math.sin(theta * CLOUD_BUMPS))
		return FxDraw.At(centre.X + math.cos(theta) * wide * bump, centre.Y + math.sin(theta) * CLOUD_TALL * bump)
	end
	local previous = at(0)
	for index = 1, count do
		local point = at(index)
		stroke(previous, point, CLOUD:Lerp(WHITE, (index % 2) * 0.3), 0.15 + index * STROKE_STAGGER * 0.6, seconds)
		previous = point
	end
end

-- A blob of melted wax on the ground where a crayon (or the miss) lands.
local function splat(x: number, color: Color3, scale: number)
	local surface = Terrain.HeightAt(FxArena.heights, x)
	local cframe = CFrame.new(FxDraw.At(x, surface + 0.1))
	local blob = FxKitArt.Piece("WaxSplat", SPLAT_SIZE * 0.2, color, cframe, SPLAT_SECONDS)
	if not blob then
		return
	end
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = blob
	FxArena.Tween(blob, 0.16, { Size = SPLAT_SIZE * scale }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	FxArena.Tween(blob, 0.5, { Transparency = 1 }, nil, nil, SPLAT_SECONDS - 0.5)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	local fx = data.fx
	if not x or not y or not radius or radius <= 0 or type(fx) ~= "table" then
		return
	end
	local center = FxDraw.At(x, y)
	if fx.crayon == "Scribble" then
		local landed = TUNE.delay + (TUNE.scatterDelay or 0) + FxKitArt.FallSeconds(TUNE.height)
		circleTarget(x, y, landed)
		scribbleCloud(x, y, landed + FRAME_TAIL)
		FxCamera.Frame(FxDraw.At(x, y + TUNE.height * 0.4), FRAME_WIDTH, landed + FRAME_TAIL)
		FxSound.Cue(data.weaponId, "Scribble", FxDraw.At(x, y + CIRCLE_LIFT))
		FxDraw.Later(0.2, function()
			FxSound.Cue(data.weaponId, "Scribble", FxDraw.At(x, y + TUNE.height * CLOUD_LIFT), 1.25)
		end)
	elseif fx.crayon == "Wax" then
		splat(x, BLUE, 1.3)
		FxDraw.Spray(center, 10, { BLUE, BLUE:Lerp(WHITE, 0.4) }, radius * 2, false, 1.2)
	elseif fx.crayon == "Drop" then
		local color = rainbow(fx.colour)
		splat(x, color, 1)
		FxDraw.Spray(center, 6, { color, color:Lerp(BLACK, 0.3) }, radius * 2.5, false, 0.9)
		FxKitArt.Stars(center + Vector3.new(0, 1, 0), 3, { color, WHITE }, 0.6, 3, 0.25)
	end
end

return Kit
