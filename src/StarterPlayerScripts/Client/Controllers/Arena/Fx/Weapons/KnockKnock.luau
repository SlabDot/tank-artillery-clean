--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

local ORANGE = Color3.fromRGB(255, 150, 50)
local BLUE = Color3.fromRGB(40, 70, 170)
local STEEL = Color3.fromRGB(150, 156, 170)
local WHITE = Color3.new(1, 1, 1)
local NOSE_ATTRIBUTE = "NoseAngle"
local REAR_CHARGE = 2
local RING_SECONDS = 0.45
local SPARK_SPEED = 26
local KNOCK_GAP = 0.12
local SECOND_KNOCK_PITCH = 1.12

local Kit: FxKitTypes.Kit = {}

local function charge(model: Model, x: number, color: Color3)
	SceneryParts.Ball("Charge", 1.9, color, Vector3.new(x, 0, 0), model, { material = Enum.Material.SmoothPlastic })
	SceneryParts.Part("Band", Vector3.new(0.35, 2, 2), STEEL, CFrame.new(x, 0, 0), model, {
		shape = Enum.PartType.Cylinder,
	})
	SceneryParts.Ball("Glint", 0.5, WHITE, Vector3.new(x - 0.3, 0.5, 0.8), model, { material = Enum.Material.Neon })
end

-- The front is +X with NoseAngle 0, so FxShells flies the pair nose-first.
local function linkedPair(): Model
	local model = Instance.new("Model")
	model.Name = "LinkedCharges"
	charge(model, 1.2, ORANGE)
	charge(model, -1.2, BLUE)
	SceneryParts.Part("Link", Vector3.new(1.6, 0.5, 0.5), STEEL, CFrame.new(), model)
	model:SetAttribute(NOSE_ATTRIBUTE, 0)
	model.WorldPivot = CFrame.new()
	return model
end

local function rearCharge(): Model
	local model = Instance.new("Model")
	model.Name = "RearCharge"
	charge(model, 0, BLUE)
	SceneryParts.Part("Cap", Vector3.new(0.8, 0.8, 0.8), STEEL, CFrame.new(-1.1, 0, 0), model)
	model:SetAttribute(NOSE_ATTRIBUTE, 0)
	model.WorldPivot = CFrame.new()
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.variant == REAR_CHARGE then
		return { build = rearCharge, trailColor = BLUE, spin = 0, scale = if info.resting then 0.6 else 0.8 }
	end
	return { build = linkedPair, trailColor = ORANGE }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.variant == REAR_CHARGE and not info.resting then
		local spot = info.samples[1]
		FxSound.Cue(info.weaponId, "Push", FxDraw.At(spot[1], spot[2]))
	end
	return nil
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	local fx = data.fx
	if not x or not y or not radius or radius <= 0 or type(fx) ~= "table" then
		return
	end
	local color = if fx.charge == REAR_CHARGE then BLUE else ORANGE
	local position = FxDraw.At(x, y)
	if fx.charge ~= REAR_CHARGE then
		FxSound.Cue(data.weaponId, "Knock", position)
		FxDraw.Later(KNOCK_GAP, function()
			FxSound.Cue(data.weaponId, "Knock", position, SECOND_KNOCK_PITCH)
		end)
	end
	FxDraw.Ring(x, y, 1, radius * 0.9, RING_SECONDS, color)
	local flash = FxBlasts.GlowBall(position, radius * 0.4, color:Lerp(WHITE, 0.3), RING_SECONDS)
	if flash then
		FxArena.Tween(flash, RING_SECONDS * 0.6, { Size = Vector3.one * radius, Transparency = 1 })
	end
	FxDraw.Spray(position, 8, { color, color:Lerp(WHITE, 0.5) }, SPARK_SPEED, true, 0.5)
end

return Kit
