--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))
local FxKitArt = require(script.Parent.Parent:WaitForChild("FxKitArt"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

type Flavour = { part: string, cream: Color3, streak: Color3 }

-- `part` is the scoop's mesh inside the authored three-scoop model, left to right.
local FLAVOURS: { Flavour } = {
	{ part = "Circle.003", cream = Color3.fromRGB(255, 150, 196), streak = Color3.fromRGB(255, 190, 222) },
	{ part = "Triple Scoop", cream = Color3.fromRGB(255, 246, 222), streak = Color3.fromRGB(255, 248, 210) },
	{ part = "Circle.004", cream = Color3.fromRGB(112, 70, 44), streak = Color3.fromRGB(214, 176, 150) },
}
local WAFER = { Color3.fromRGB(222, 170, 98), Color3.fromRGB(196, 140, 72), Color3.fromRGB(240, 200, 130) }
local SPLAT_SECONDS = 0.7
local SPLAT_PITCHES = { 1.12, 1, 0.88 }

local Kit: FxKitTypes.Kit = {}

local function flavourOf(index: any): Flavour
	return FLAVOURS[if type(index) == "number" then index else 2] or FLAVOURS[2]
end

local function oneScoop(flavour: Flavour): Model
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local models = assets and assets:FindFirstChild("WeaponModels")
	local source = models and models:FindFirstChild("TripleScoop")
	local scoop = source and source:FindFirstChild(flavour.part, true)
	return FxKitArt.Body("Scoop", function(model: Model): BasePart
		if source and source:IsA("Model") and scoop and scoop:IsA("BasePart") then
			local part = scoop:Clone()
			part.Anchored = true
			-- Keeps the scoop turned the way it sits in the authored model (cone down).
			part.PivotOffset = part.CFrame:ToObjectSpace(source:GetPivot())
			part.Parent = model
			return part
		end
		return SceneryParts.Ball("Scoop", 2, flavour.cream, Vector3.zero, model)
	end)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	local flavour = flavourOf(info.variant)
	return {
		build = function(): Model
			return oneScoop(flavour)
		end,
		trail = false,
		spin = 0,
	}
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	return FxKitArt.Streak({ color = flavourOf(info.variant).streak, width = 0.9, lifetime = 0.4 })
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.flavour ~= nil
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	local fx = data.fx
	if not x or not y or not radius or radius <= 0 or type(fx) ~= "table" then
		return
	end
	local flavour = flavourOf(fx.flavour)
	local center = FxDraw.At(x, y)
	FxSound.Cue(data.weaponId, "Splat", center, SPLAT_PITCHES[fx.flavour])
	local full = Vector3.new(radius * 1.3, radius * 0.55, 1)
	local splat = FxKitArt.Piece("Splat", full * 0.2, flavour.cream, CFrame.new(center), SPLAT_SECONDS)
	if splat then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = splat
		FxArena.Tween(splat, SPLAT_SECONDS * 0.3, { Size = full }, Enum.EasingStyle.Back)
		FxArena.Tween(splat, SPLAT_SECONDS * 0.7, { Transparency = 1 }, nil, nil, SPLAT_SECONDS * 0.3)
	end
	FxDraw.Spray(center, 10, { flavour.cream, flavour.streak }, radius * 2.5, false, 0.9)
	FxDraw.Spray(center, 8, WAFER, radius * 2, false, 1.2)
end

return Kit
