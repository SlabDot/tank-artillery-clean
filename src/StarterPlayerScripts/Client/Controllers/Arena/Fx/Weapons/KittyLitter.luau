--!strict
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))
local FxKitArt = require(script.Parent.Parent:WaitForChild("FxKitArt"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

local LAVENDER = Color3.fromRGB(196, 168, 245)
local PASTELS = {
	Color3.fromRGB(255, 182, 210),
	Color3.fromRGB(170, 236, 200),
	Color3.fromRGB(160, 210, 255),
	Color3.fromRGB(255, 236, 150),
	Color3.fromRGB(214, 180, 255),
}
local DUST = Color3.fromRGB(214, 200, 176)
local GRAINS = { Color3.fromRGB(226, 214, 190), Color3.fromRGB(190, 176, 150) }
local PAW_EVERY = 0.14
local PATTER_PITCH_STEP = 0.06

local Kit: FxKitTypes.Kit = {}

local function pastel(index: any): Color3
	return PASTELS[if type(index) == "number" then index else 1] or PASTELS[1]
end

local function pellet(color: Color3): Model
	return FxKitArt.Body("Pellet", function(model: Model): BasePart
		local ball = SceneryParts.Ball("Pellet", 1, color, Vector3.zero, model)
		for _, side in { -1, 1 } do
			local ear = CFrame.new(side * 0.28, 0.42, 0) * CFrame.Angles(0, 0, -side * 0.5)
			SceneryParts.Part("Ear", Vector3.new(0.3, 0.3, 0.3), color, ear, model)
		end
		return ball
	end)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Pellet" then
		local color = pastel(info.variant)
		return {
			build = function(): Model
				return pellet(color)
			end,
			trailColor = color,
			spin = 0,
		}
	end
	return { trailColor = LAVENDER }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Pellet" then
		return nil
	end
	local opened = FxKitArt.EndedInAir(info.samples)
	local paws = FxKitArt.Every(PAW_EVERY, function(position: Vector3)
		FxKitArt.Paw(position, LAVENDER, 0.45, 0.5, true)
	end)
	return FxKitArt.Combine(paws, {
		Finish = function(position: Vector3)
			if opened then
				FxKitArt.Puff(position, 6, LAVENDER, 0.6)
				FxKitArt.Paw(position, LAVENDER, 1.2, 0.5, true)
				FxSound.Cue(info.weaponId, "Open", position)
			end
		end,
	})
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.pellet ~= nil
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	local fx = data.fx
	if not x or not y or not radius or radius <= 0 or type(fx) ~= "table" then
		return
	end
	local center = FxDraw.At(x, y)
	local pellet = if type(fx.pellet) == "number" then fx.pellet else 1
	FxSound.Cue(data.weaponId, "Patter", center, 1 + (pellet - 1) * PATTER_PITCH_STEP)
	FxKitArt.Paw(center + Vector3.new(0, radius * 0.25, 0), pastel(fx.pellet), radius * 0.4, 0.7, false)
	FxKitArt.Puff(center, 8, DUST, radius / 8)
	FxDraw.Spray(center, 8, GRAINS, radius * 2.2, false, 0.9)
end

return Kit
