--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBursts = require(script.Parent.Parent:WaitForChild("FxBursts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

local CORAL = Color3.fromRGB(255, 120, 150)
local PINKS = { CORAL, Color3.fromRGB(255, 160, 200), Color3.fromRGB(240, 90, 170), Color3.fromRGB(255, 200, 220) }
local LEAF = Color3.fromRGB(90, 180, 70)
local HEART = Color3.fromRGB(255, 220, 90)
local FLOWER_PETALS = 6
local OPEN_SECONDS = 0.3
local PETAL_SPIN = 7
local PUFF_SPEED = 18
local SECOND_POP_DELAY = 0.1
local SECOND_POP_PITCH = 1.15

local Kit: FxKitTypes.Kit = {}

local function flower(): Model
	local model = Instance.new("Model")
	model.Name = "Flower"
	for _, side in { -1, 1 } do
		local cframe = CFrame.new(side * 1.6, -0.6, -0.2) * CFrame.Angles(0, 0, side * math.rad(-25))
		SceneryParts.Blob("Leaf", Vector3.new(2.6, 0.5, 1.2), LEAF, cframe, model)
	end
	for index = 1, FLOWER_PETALS do
		local theta = math.pi * 2 * index / FLOWER_PETALS
		local cframe = CFrame.new(math.cos(theta) * 1.1, 0.6 + math.sin(theta) * 1.1, 0) * CFrame.Angles(0, 0, theta)
		SceneryParts.Blob("Petal", Vector3.new(2, 1.1, 0.5), PINKS[index % #PINKS + 1], cframe, model)
	end
	SceneryParts.Ball("Heart", 1.1, HEART, Vector3.new(0, 0.6, 0.4), model)
	model.WorldPivot = CFrame.new()
	return model
end

local function petal(variant: number?): () -> Model
	return function(): Model
		local model = Instance.new("Model")
		model.Name = "PetalBomb"
		local color = PINKS[((variant or 1) - 1) % #PINKS + 1]
		SceneryParts.Blob("Petal", Vector3.new(1.8, 0.9, 0.5), color, CFrame.new(), model)
		SceneryParts.Ball("Tip", 0.45, color:Lerp(Color3.new(1, 1, 1), 0.5), Vector3.new(0.7, 0, 0.2), model)
		model.WorldPivot = CFrame.new()
		return model
	end
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Pod" then
		return { build = flower, spin = 0 }
	elseif info.kind == "Petal" then
		return { build = petal(info.variant), spin = PETAL_SPIN, trailColor = PINKS[2] }
	end
	return { spin = 1, trailColor = CORAL }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Pod" then
		return nil
	end
	local spot = info.samples[1]
	FxSound.Cue(info.weaponId, "Open", FxDraw.At(spot[1], spot[2]))
	local scale: number? = nil
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			if not body or elapsed > OPEN_SECONDS * 2 then
				return
			end
			scale = scale or body:GetScale()
			body:ScaleTo((scale :: number) * (0.35 + 0.65 * math.min(1, elapsed / OPEN_SECONDS)))
		end,
		Finish = function(position: Vector3)
			FxSound.Cue(info.weaponId, "Launch", position)
			FxDraw.Later(SECOND_POP_DELAY, function()
				FxSound.Cue(info.weaponId, "Launch", position, SECOND_POP_PITCH)
			end)
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local position = FxDraw.At(x, y)
	FxDraw.Spray(position, 12, PINKS, PUFF_SPEED, false, 1.4)
	FxBursts.Emit(position, 8, {
		color = ColorSequence.new(PINKS[2], PINKS[4]),
		size = FxArena.Fade(1.5, 4),
		transparency = FxArena.Fade(0.3, 1),
		lifetime = NumberRange.new(0.5, 0.9),
		speed = NumberRange.new(4, 10),
		spread = Vector2.new(180, 180),
		drag = 3,
	})
end

return Kit
