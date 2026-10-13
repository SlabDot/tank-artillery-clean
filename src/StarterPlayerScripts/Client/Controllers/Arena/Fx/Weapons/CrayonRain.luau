--!strict

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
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
local RAINBOW = {
	Color3.fromRGB(255, 70, 70),
	Color3.fromRGB(255, 160, 50),
	Color3.fromRGB(255, 230, 60),
	Color3.fromRGB(90, 220, 90),
	Color3.fromRGB(70, 150, 255),
	Color3.fromRGB(170, 100, 255),
}
local SCRIBBLE_LIFT = 7
local SCRIBBLE_WIDTH = 9
local SCRIBBLE_STROKES = 10
local SCRIBBLE_THICKNESS = 0.45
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

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Crayon" then
		local whistled = false
		return {
			Step = function(_elapsed: number, position: Vector3)
				if not whistled then
					whistled = true
					FxSound.Cue(info.weaponId, "Whistle", position)
				end
			end,
		}
	end
	return FxKitArt.Streak({ color = BLUE, width = 0.35, lifetime = 0.6, wobble = 0.9, wobbleSpeed = 28 })
end

-- A glowing zig-zag of rainbow strokes above the tank, held until the crayons land.
local function scribble(x: number, y: number)
	local rng = FxArena.rng
	local seconds = TUNE.delay + 0.9
	local previous = FxDraw.At(x - SCRIBBLE_WIDTH / 2, y + SCRIBBLE_LIFT)
	for index = 1, SCRIBBLE_STROKES do
		local along = x - SCRIBBLE_WIDTH / 2 + SCRIBBLE_WIDTH * index / SCRIBBLE_STROKES
		local point = FxDraw.At(along, y + SCRIBBLE_LIFT + rng:NextNumber(-1.4, 1.4))
		local length = (point - previous).Magnitude
		local size = Vector3.new(SCRIBBLE_THICKNESS, SCRIBBLE_THICKNESS, length)
		local cframe = CFrame.lookAt((point + previous) / 2, point)
		local stroke = FxDraw.Neon("Scribble", size, rainbow(index), cframe, seconds)
		if stroke then
			stroke.Transparency = 1
			FxArena.Tween(stroke, 0.06, { Transparency = 0 }, nil, nil, index * 0.03)
			FxArena.Tween(stroke, 0.4, { Transparency = 1 }, nil, nil, seconds - 0.4)
		end
		previous = point
	end
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	local fx = data.fx
	if not x or not y or not radius or radius <= 0 or type(fx) ~= "table" then
		return
	end
	local center = FxDraw.At(x, y)
	if fx.crayon == "Scribble" then
		scribble(x, y)
		local seconds = TUNE.delay + FxKitArt.FallSeconds(TUNE.height) + FRAME_TAIL
		FxCamera.Frame(FxDraw.At(x, y + TUNE.height * 0.4), FRAME_WIDTH, seconds)
		FxSound.Cue(data.weaponId, "Scribble", FxDraw.At(x, y + SCRIBBLE_LIFT))
	elseif fx.crayon == "Wax" then
		FxDraw.Spray(center, 10, { BLUE, BLUE:Lerp(Color3.new(1, 1, 1), 0.4) }, radius * 2, false, 1.2)
	elseif fx.crayon == "Drop" then
		FxDraw.Spray(center, 5, { rainbow(fx.colour) }, radius * 2, false, 0.9)
	end
end

return Kit
