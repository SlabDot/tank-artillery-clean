--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local SceneryParts = require("../SceneryParts")
local FxKitArt = require("../FxKitArt")
local FxSound = require("../FxSound")

type Flavour = { part: string, cream: Color3, streak: Color3 }

-- `part` is the scoop's mesh inside the authored three-scoop model, left to right.
local FLAVOURS: { Flavour } = {
	{ part = "Circle.003", cream = Color3.fromRGB(255, 150, 196), streak = Color3.fromRGB(255, 190, 222) },
	{
		part = "Triple Scoop",
		cream = Color3.fromRGB(255, 246, 222),
		streak = Color3.fromRGB(255, 248, 210),
	},
	{ part = "Circle.004", cream = Color3.fromRGB(112, 70, 44), streak = Color3.fromRGB(214, 176, 150) },
}
local WAFER = { Color3.fromRGB(222, 170, 98), Color3.fromRGB(196, 140, 72), Color3.fromRGB(240, 200, 130) }
local CHERRY = Color3.fromRGB(220, 30, 50)
local STEM = Color3.fromRGB(90, 140, 60)
local CHERRY_FLAVOUR = 2
local CHERRY_SIZE = 0.32
local SPLAT_SECONDS = 1.1
local SPLAT_PITCHES = { 1.12, 1, 0.88 }
-- In flight each scoop melts a little: a cream drop falls off it every MELT_EVERY seconds.
local MELT_EVERY = 0.07
local MELT_SIZE = 0.35
local MELT_FALL = 3
local MELT_SECONDS = 0.45
local DRIPS = 3
local DRIP_SECONDS = 0.9
local CHERRY_HOP = 0.55
local CHERRY_BOUNCE = 0.3
local CHERRY_REST = 0.7

local Kit: FxKitTypes.Kit = {}

local function flavourOf(index: any): Flavour
	return FLAVOURS[if type(index) == "number" then index else 2] or FLAVOURS[2]
end

local function animate(seconds: number, step: (t: number) -> boolean)
	local start = os.clock()
	local real = math.max(FxArena.Real(seconds), 1e-3)
	local connection: RBXScriptConnection? = nil
	connection = RunService.Heartbeat:Connect(function()
		local t = math.min((os.clock() - start) / real, 1)
		if not step(t) or t >= 1 then
			(connection :: RBXScriptConnection):Disconnect()
		end
	end)
end

local function groundY(worldX: number): number
	return FxArena.origin.Y + Terrain.HeightAt(FxArena.heights, worldX - FxArena.origin.X)
end

-- `top` is turned like the drawn scoop, so the cherry sits upright however the authored model is rotated.
local function cherryOn(model: Model, top: CFrame, size: number)
	SceneryParts.Ball("Cherry", size, CHERRY, (top * CFrame.new(0, size * 0.35, 0)).Position, model)
	local stem = top * CFrame.new(size * 0.15, size * 0.95, 0) * CFrame.Angles(0, 0, -0.4)
	SceneryParts.Part("Stem", Vector3.new(size * 0.12, size * 0.7, size * 0.12), STEM, stem, model)
end

local function oneScoop(flavour: Flavour, cherry: boolean): Model
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local models = assets and assets:FindFirstChild("WeaponModels")
	local source = models and models:FindFirstChild("TripleScoop")
	local scoop = source and source:FindFirstChild(flavour.part, true)
	return FxKitArt.Body("Scoop", function(model: Model): BasePart
		if source and source:IsA("Model") and scoop and scoop:IsA("BasePart") then
			local part = scoop:Clone()
			part.Anchored = true
			-- Keeps the scoop turned the way it sits in the authored model (cone down).
			local pivot = source:GetPivot()
			local offset = part.CFrame:ToObjectSpace(pivot)
			local reach = math.max(part.Size.X, part.Size.Y, part.Size.Z)
			local top = pivot.Rotation + part.Position + pivot.UpVector * reach * 0.45
			part.PivotOffset = offset.Rotation + ArenaScale.Vector(offset.Position)
			part.Size = ArenaScale.Vector(part.Size)
			part.CFrame = ArenaScale.OutFrame(part.CFrame)
			for _, child in part:GetChildren() do
				ArenaScale.Fit(child)
			end
			part.Parent = model
			if cherry then
				cherryOn(model, top, reach * CHERRY_SIZE)
			end
			return part
		end
		local ball = SceneryParts.Ball("Scoop", 2, flavour.cream, Vector3.zero, model)
		if cherry then
			cherryOn(model, CFrame.new(0, 0.9, 0), 2 * CHERRY_SIZE)
		end
		return ball
	end)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	local flavour = flavourOf(info.variant)
	local cherry = info.variant == CHERRY_FLAVOUR
	return {
		build = function(): Model
			return oneScoop(flavour, cherry)
		end,
		trail = false,
		spin = 0,
	}
end

local function melt(position: Vector3, cream: Color3)
	local drop = FxKitArt.Piece("Melt", Vector3.one * MELT_SIZE, cream, CFrame.new(position), MELT_SECONDS + 0.1, {
		shape = Enum.PartType.Ball,
	})
	if drop then
		local goal = { Position = position - Vector3.new(0, MELT_FALL, 0), Size = Vector3.one * MELT_SIZE * 0.4 }
		FxArena.Tween(drop, MELT_SECONDS, goal, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		FxArena.Tween(drop, MELT_SECONDS * 0.5, { Transparency = 1 }, nil, nil, MELT_SECONDS * 0.5)
	end
end

-- Upright scoops on a smooth streak of their flavour, melting a drop at a time as they fly.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local flavour = flavourOf(info.variant)
	local streak = FxKitArt.Streak({ color = flavour.streak, width = 0.7, lifetime = 0.3 })
	local drops = FxKitArt.Every(MELT_EVERY, function(position: Vector3)
		melt(position, flavour.cream)
	end)
	return FxKitArt.Combine(streak, drops)
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.flavour ~= nil
end

local function splat(center: Vector3, radius: number, cream: Color3)
	local full = Vector3.new(radius * 1.3, radius * 0.55, 1)
	local piece = FxKitArt.Piece("Splat", full * 0.2, cream, CFrame.new(center), SPLAT_SECONDS)
	if not piece then
		return
	end
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = piece
	local squash = full * Vector3.new(1.12, 0.82, 1)
	FxArena.Tween(piece, SPLAT_SECONDS * 0.2, { Size = full }, Enum.EasingStyle.Back)
	FxArena.Tween(piece, SPLAT_SECONDS * 0.12, { Size = squash }, Enum.EasingStyle.Sine, nil, SPLAT_SECONDS * 0.2)
	FxArena.Tween(piece, SPLAT_SECONDS * 0.15, { Size = full }, Enum.EasingStyle.Sine, nil, SPLAT_SECONDS * 0.32)
	FxArena.Tween(piece, SPLAT_SECONDS * 0.5, { Transparency = 1 }, nil, nil, SPLAT_SECONDS * 0.5)
end

local function drips(center: Vector3, radius: number, cream: Color3)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(DRIPS) do
		local spot = center + Vector3.new(rng:NextNumber(-0.45, 0.45) * radius, -radius * 0.18, 0.4)
		local width = radius * rng:NextNumber(0.07, 0.11)
		local drip = FxKitArt.Piece("Drip", Vector3.one * width, cream, CFrame.new(spot), DRIP_SECONDS + 0.3)
		if drip then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = drip
			local fall = radius * rng:NextNumber(0.2, 0.32)
			local goal = {
				Size = Vector3.new(width * 0.8, width * 2.6, width),
				Position = spot - Vector3.new(0, fall, 0),
			}
			FxArena.Tween(drip, DRIP_SECONDS, goal, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0.15)
			FxArena.Tween(drip, 0.3, { Transparency = 1 }, nil, nil, DRIP_SECONDS)
		end
	end
end

local function hop(part: BasePart, from: Vector3, toX: number, height: number, seconds: number, done: () -> ())
	local landY = groundY(toX) + ArenaScale.Unstuds(part.Size.Y) / 2
	animate(seconds, function(t: number): boolean
		if not part.Parent then
			return false
		end
		local x = from.X + (toX - from.X) * t
		local y = from.Y + (landY - from.Y) * t + height * 4 * t * (1 - t)
		part.CFrame = ArenaScale.OutFrame(CFrame.new(x, y, from.Z) * CFrame.Angles(0, 0, (from.X - x) * 0.6))
		if t >= 1 then
			done()
		end
		return true
	end)
end

-- The vanilla scoop's cherry survives the splat: it pings off, bounces once and sits there a moment.
local function cherryHop(center: Vector3, radius: number)
	local size = math.max(radius * 0.14, 0.6)
	local seconds = FxArena.Real(CHERRY_HOP + CHERRY_BOUNCE) + CHERRY_REST + 0.5
	local look = { shape = Enum.PartType.Ball }
	local cherry = FxKitArt.Piece("Cherry", Vector3.one * size, CHERRY, CFrame.new(center), seconds, look)
	if not cherry then
		return
	end
	local side = if FxArena.rng:NextNumber() < 0.5 then -1 else 1
	local first = center.X + side * radius * 0.7
	FxSound.Cue("TripleScoop", "Cherry", center)
	hop(cherry, center, first, radius * 0.6, CHERRY_HOP, function()
		local landed = ArenaScale.In(cherry.Position)
		FxSound.Cue("TripleScoop", "Cherry", landed, 0.8)
		hop(cherry, landed, first + side * radius * 0.25, radius * 0.18, CHERRY_BOUNCE, function()
			FxArena.Tween(cherry, 0.35, { Transparency = 1 }, nil, nil, CHERRY_REST)
		end)
	end)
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
	splat(center, radius, flavour.cream)
	drips(center, radius, flavour.cream)
	FxDraw.Spray(center, 10, { flavour.cream, flavour.streak }, radius * 2.5, false, 0.9)
	FxDraw.Spray(center, 8, WAFER, radius * 2, false, 1.2)
	if fx.flavour == CHERRY_FLAVOUR then
		cherryHop(center + Vector3.new(0, radius * 0.2, 0.5), radius)
	end
end

return Kit
