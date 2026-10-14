--!strict
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBursts = require("../FxBursts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local CORAL = Color3.fromRGB(255, 120, 150)
local PINKS = { CORAL, Color3.fromRGB(255, 160, 200), Color3.fromRGB(240, 90, 170), Color3.fromRGB(255, 200, 220) }
local LEAF = Color3.fromRGB(90, 180, 70)
local HEART = Color3.fromRGB(255, 220, 90)
local POLLEN = Color3.fromRGB(255, 230, 120)
local FLOWER_PETALS = 6
local HEART_AT = Vector3.new(0, 0.6, 0)
local OPEN_SECONDS = 0.3
local PUFF_SPEED = 18
local SECOND_POP_DELAY = 0.1
local SECOND_POP_PITCH = 1.15
local WINDUP_SPIN = 26
local CROUCH_LEAD = 0.15
local CROUCH = 0.12
local FLUTTER_SPEED = 9
local FLUTTER_TILT = 0.9
local FLUTTER_SWAY = 0.6
local BUD_PETALS = 5
local BUD_GROW = 0.25
local BUD_HOLD = 0.45
local BUD_WILT = 0.5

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
		local cframe = CFrame.new(HEART_AT + Vector3.new(math.cos(theta), math.sin(theta), 0) * 1.1)
			* CFrame.Angles(0, 0, theta)
		SceneryParts.Blob("Petal", Vector3.new(2, 1.1, 0.5), PINKS[index % #PINKS + 1], cframe, model)
	end
	SceneryParts.Ball("Heart", 1.1, HEART, HEART_AT + Vector3.new(0, 0, 0.4), model)
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	return model
end

local function petal(variant: number?): () -> Model
	return function(): Model
		local model = Instance.new("Model")
		model.Name = "PetalBomb"
		local color = PINKS[((variant or 1) - 1) % #PINKS + 1]
		SceneryParts.Blob("Petal", Vector3.new(1.8, 0.9, 0.5), color, CFrame.new(), model)
		SceneryParts.Ball("Tip", 0.45, color:Lerp(Color3.new(1, 1, 1), 0.5), Vector3.new(0.7, 0, 0.2), model)
		model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
		return model
	end
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Pod" then
		return { build = flower, spin = 0 }
	elseif info.kind == "Petal" then
		return { build = petal(info.variant), spin = 0, trailColor = PINKS[2] }
	end
	return { spin = 1, trailColor = CORAL }
end

-- Petals in flight flutter like falling leaves, rocking side to side instead of tumbling.
local function flutter(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local phase = (info.variant or 1) * 1.7
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if not body then
				return
			end
			local rock = math.sin(elapsed * FLUTTER_SPEED + phase)
			local sway = Vector3.new(math.cos(elapsed * FLUTTER_SPEED + phase) * FLUTTER_SWAY, 0, 0)
			body:PivotTo(ArenaScale.OutFrame(CFrame.new(position + sway) * CFrame.Angles(0, 0, rock * FLUTTER_TILT)))
		end,
	}
end

type Spinner = { part: BasePart, offset: CFrame }

-- Opens up, then winds its petals round like a pinwheel, faster and faster, crouches, and flings them.
local function pod(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local spot = info.samples[1]
	FxSound.Cue(info.weaponId, "Open", FxDraw.At(spot[1], spot[2]))
	local scale: number? = nil
	local spinners: { Spinner }? = nil
	local windup = math.max(info.flight - OPEN_SECONDS, 1e-3)
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			if not body then
				return
			end
			scale = scale or body:GetScale()
			local full = scale :: number
			if elapsed < OPEN_SECONDS then
				body:ScaleTo(full * (0.35 + 0.65 * elapsed / OPEN_SECONDS))
				return
			end
			local crouch = math.clamp(1 - (info.flight - elapsed) / CROUCH_LEAD, 0, 1)
			body:ScaleTo(full * (1 - CROUCH * crouch))
			local pivot = body:GetPivot()
			if not spinners then
				local found = {}
				for _, part in body:GetChildren() do
					if part:IsA("BasePart") and part.Name == "Petal" then
						table.insert(found, { part = part, offset = pivot:ToObjectSpace(part.CFrame) })
					end
				end
				spinners = found
			end
			local u = math.clamp((elapsed - OPEN_SECONDS) / windup, 0, 1)
			local angle = WINDUP_SPIN * windup * u * u * u / 3
			local heart = CFrame.new(ArenaScale.Vector(HEART_AT * body:GetScale()))
			local turn = pivot * heart * CFrame.Angles(0, 0, angle) * heart:Inverse()
			for _, spinner in spinners :: { Spinner } do
				local offset = spinner.offset
				local shrink = 1 - CROUCH * crouch
				spinner.part.CFrame = turn * (offset - offset.Position + offset.Position * shrink)
			end
		end,
		Finish = function(position: Vector3)
			FxKitArt.Puff(position + Vector3.new(0, 1, 0), 6, POLLEN, 0.5)
			FxSound.Cue(info.weaponId, "Launch", position)
			FxDraw.Later(SECOND_POP_DELAY, function()
				FxSound.Cue(info.weaponId, "Launch", position, SECOND_POP_PITCH)
			end)
		end,
	}
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Pod" then
		return pod(info)
	elseif info.kind == "Petal" then
		return flutter(info)
	end
	return nil
end

-- The after-beat: where a petal lands, a little flower pops up out of the ground, then wilts and droops away.
local function bud(x: number, radius: number)
	local ground = FxDraw.At(x, Terrain.HeightAt(FxArena.heights, x))
	local size = math.max(radius * 0.28, 1)
	local center = ground + Vector3.new(0, size * 0.9, 0.6)
	local seconds = BUD_GROW + BUD_HOLD + BUD_WILT + 0.2
	local droop = Vector3.new(0, -size * 0.8, 0)
	FxSound.Cue("BloomBoom", "Bud", center)
	local heart = FxKitArt.Piece("Bud", Vector3.one * 0.1, HEART, CFrame.new(center), seconds, {
		shape = Enum.PartType.Ball,
	})
	if heart then
		FxArena.Tween(heart, BUD_GROW, { Size = Vector3.one * size * 0.5 }, Enum.EasingStyle.Back)
		local wilt = { Size = Vector3.one * 0.1, Position = center + droop, Transparency = 1 }
		FxArena.Tween(heart, BUD_WILT, wilt, nil, Enum.EasingDirection.In, BUD_GROW + BUD_HOLD)
	end
	for index = 1, BUD_PETALS do
		local theta = math.pi * 2 * index / BUD_PETALS + math.pi / 2
		local out = Vector3.new(math.cos(theta), math.sin(theta), 0) * size * 0.45
		local full = Vector3.new(size * 0.55, size * 0.35, size * 0.15)
		local cframe = CFrame.new(center + out) * CFrame.Angles(0, 0, theta)
		local leaf = FxKitArt.Piece("BudPetal", full * 0.2, PINKS[index % #PINKS + 1], CFrame.new(center), seconds)
		if leaf then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = leaf
			FxArena.Tween(leaf, BUD_GROW, { Size = full, CFrame = cframe }, Enum.EasingStyle.Back)
			local wilted = CFrame.new(center + out * 0.6 + droop) * CFrame.Angles(0, 0, -math.pi / 2)
			local wilt = { CFrame = wilted, Size = full * 0.5, Transparency = 1 }
			FxArena.Tween(leaf, BUD_WILT, wilt, nil, Enum.EasingDirection.In, BUD_GROW + BUD_HOLD)
		end
	end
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
	bud(x, radius)
end

return Kit
