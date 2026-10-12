--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local SceneryParts = require(script.Parent:WaitForChild("SceneryParts"))

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local NEON = Enum.Material.Neon
local FLAT = 0.2
local FACE_CAMERA = CFrame.Angles(0, math.pi / 2, 0)
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)
local DIAMOND = CFrame.Angles(0, 0, math.pi / 4)
local DISC: SceneryParts.Look = { shape = Enum.PartType.Cylinder }
local FOSSIL_SCALE = 1.35

-- Every buried piece stays within this many studs (times its scale) of its centre, so placement can keep
-- it clear of the diggable ground above y = 0.
local REACH = 6

type Theme = SceneryConfig.Theme
type Glow = { BasePart }?
export type Builder = (model: Model, at: Vector3, s: number, theme: Theme, rng: Random) -> Glow

local SceneryBuried = {}

SceneryBuried.Reach = REACH

local function pick(list: { Color3 }, rng: Random): Color3
	return list[rng:NextInteger(1, #list)]
end

local function tilt(position: Vector3, angle: number): CFrame
	return CFrame.new(position) * CFrame.Angles(0, 0, angle)
end

local function disc(model: Model, name: string, diameter: number, color: Color3, position: Vector3): Part
	local size = Vector3.new(FLAT, diameter, diameter)
	return SceneryParts.Part(name, size, color, CFrame.new(position) * FACE_CAMERA, model, DISC)
end

local function stick(model: Model, name: string, from: Vector3, to: Vector3, width: number, color: Color3): Part
	local span = to - from
	local frame = tilt((from + to) / 2, math.atan2(span.Y, span.X))
	return SceneryParts.Part(name, Vector3.new(span.Magnitude + width * 0.6, width, FLAT), color, frame, model)
end

local function buildStone(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local color = SceneryParts.Jitter(pick(theme.buriedColors, rng), rng, 0.05)
	local size = Vector3.new(rng:NextNumber(2.6, 4.6), rng:NextNumber(1.8, 3), FLAT) * s
	SceneryParts.Blob("Stone", size, color, tilt(at, rng:NextNumber(-0.4, 0.4)), model)
	local shine = at + Vector3.new(-size.X * 0.18, size.Y * 0.18, 0.1)
	SceneryParts.Blob("Shine", size * Vector3.new(0.35, 0.3, 1), color:Lerp(WHITE, 0.35), CFrame.new(shine), model)
	return nil
end

local function buildRoot(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local color = theme.trunk:Lerp(BLACK, 0.15)
	local point = at + Vector3.new(0, 4 * s, 0)
	local heading = -math.pi / 2 + rng:NextNumber(-0.6, 0.6)
	for index = 1, 4 do
		local length = (4.2 - index * 0.5) * s
		local nextPoint = point + Vector3.new(math.cos(heading), math.sin(heading), 0) * length
		stick(model, "Root", point, nextPoint, (1.1 - index * 0.18) * s, color)
		point = nextPoint
		heading += rng:NextNumber(0.5, 0.9) * (if index % 2 == 0 then 1 else -1)
	end
	return nil
end

local function buildStreak(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local color = pick(theme.buriedColors, rng)
	local angle = rng:NextNumber(-0.35, 0.35)
	local length = rng:NextNumber(7, 11) * s
	SceneryParts.Part("Streak", Vector3.new(length, 0.7 * s, FLAT), color, tilt(at, angle), model)
	local offset = Vector3.new(-math.sin(angle), math.cos(angle), 0.05) * 1.1 * s
	local thin = Vector3.new(length * 0.6, 0.35 * s, FLAT)
	SceneryParts.Part("Streak", thin, color:Lerp(WHITE, 0.4), tilt(at + offset, angle), model)
	return nil
end

local function buildCrystal(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local glow: { BasePart } = {}
	for index, lean in { -0.5, 0, 0.45 } do
		local size = (if index == 2 then 2.6 else 1.8) * s
		local position = at + Vector3.new(lean * 2.4 * s, (if index == 2 then 1 else 0) * s, index * 0.02)
		local color = if index == 2 then theme.glow else theme.glow:Lerp(WHITE, 0.25)
		local shape = Vector3.new(size * 0.7, size * 1.3, FLAT)
		local look: SceneryParts.Look = { material = NEON, transparency = 0.1 }
		local shard = SceneryParts.Part("Crystal", shape, color, tilt(position, lean), model, look)
		table.insert(glow, shard)
	end
	return glow
end

local function buildShell(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local color = pick(theme.buriedColors, rng)
	local frame = tilt(at, rng:NextNumber(-0.6, 0.6))
	SceneryParts.Blob("Shell", Vector3.new(3.6, 3, FLAT) * s, color, frame, model)
	local rib = color:Lerp(BLACK, 0.2)
	for _, angle in { -0.5, 0, 0.5 } do
		local ribFrame = frame * CFrame.new(math.sin(angle) * 0.7 * s, 0.1 * s, 0.05) * CFrame.Angles(0, 0, -angle)
		SceneryParts.Part("Rib", Vector3.new(0.25, 2.4, FLAT) * s, rib, ribFrame, model)
	end
	SceneryParts.Part("Hinge", Vector3.new(1.4, 0.7, FLAT) * s, rib, frame * CFrame.new(0, -1.4 * s, 0.06), model)
	return nil
end

local function spiral(model: Model, at: Vector3, s: number, outer: Color3, inner: Color3)
	for index, size in { 4, 2.8, 1.7, 0.8 } do
		local color = if index % 2 == 1 then outer else inner
		local shift = Vector3.new((4 - size) * 0.18 * s, 0, index * 0.03)
		disc(model, "Whorl", size * s, color, at + shift)
	end
end

local function buildSpiral(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local color = pick(theme.buriedColors, rng)
	spiral(model, at, s, color, color:Lerp(BLACK, 0.18))
	return nil
end

local function buildPocket(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local size = Vector3.new(rng:NextNumber(3.4, 5), rng:NextNumber(2.4, 3.4), FLAT) * s
	SceneryParts.Blob("Rim", size, theme.glow:Lerp(BLACK, 0.35), CFrame.new(at), model)
	local coreAt = CFrame.new(at + Vector3.new(0, 0, 0.05))
	local core = SceneryParts.Blob("Core", size * Vector3.new(0.75, 0.7, 1), theme.glow, coreAt, model)
	local sparkAt = at + Vector3.new(-size.X * 0.15, size.Y * 0.12, 0.1)
	local spark = SceneryParts.Ball("Spark", 0.6 * s, theme.glow:Lerp(WHITE, 0.6), sparkAt, model, { material = NEON })
	return { core, spark }
end

local function buildBone(model: Model, at: Vector3, s: number, color: Color3, angle: number)
	local frame = tilt(at, angle)
	SceneryParts.Part("Shaft", Vector3.new(6, 1.2, FLAT) * s, color, frame, model)
	for _, sideX in { -1, 1 } do
		for _, side in { -1, 1 } do
			local knob = (frame * CFrame.new(sideX * 3.1 * s, side * 0.65 * s, 0.03)).Position
			SceneryParts.Ball("Knob", 1.7 * s, color, knob, model)
		end
	end
end

local function buildRibs(model: Model, at: Vector3, s: number, color: Color3)
	SceneryParts.Part("Spine", Vector3.new(8, 0.9, FLAT) * s, color, CFrame.new(at + Vector3.new(0, 2 * s, 0)), model)
	for index = 1, 4 do
		local x = (index - 2.5) * 2 * s
		local frame = tilt(at + Vector3.new(x + 0.4 * s, -0.2 * s, 0.03), 0.25)
		SceneryParts.Part("Rib", Vector3.new(0.7, 4.2 - math.abs(index - 2.5) * 0.6, FLAT) * s, color, frame, model)
	end
	local skullAt = CFrame.new(at + Vector3.new(-4.8 * s, 2.4 * s, 0.03))
	SceneryParts.Blob("Skull", Vector3.new(3, 2.2, FLAT) * s, color, skullAt, model)
end

local function buildFossil(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local color = pick(theme.buriedColors, rng)
	local big = s * FOSSIL_SCALE
	local style = rng:NextInteger(1, 3)
	if style == 1 then
		buildBone(model, at, big * 0.8, color, rng:NextNumber(-0.5, 0.5))
	elseif style == 2 then
		buildRibs(model, at, big * 0.7, color)
	else
		spiral(model, at, big, color, color:Lerp(BLACK, 0.15))
	end
	return nil
end

local function buildAmber(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local size = Vector3.new(rng:NextNumber(2.4, 3.4), rng:NextNumber(2.8, 3.8), FLAT) * s
	local amber = SceneryParts.Blob("Amber", size, theme.glow, tilt(at, rng:NextNumber(-0.4, 0.4)), model, {
		material = NEON,
		transparency = 0.2,
	})
	local bugAt = CFrame.new(at + Vector3.new(0, 0, 0.05))
	SceneryParts.Blob("Bug", Vector3.new(0.9, 0.6, FLAT) * s, theme.glow:Lerp(BLACK, 0.6), bugAt, model)
	return { amber }
end

local function buildBubble(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local size = rng:NextNumber(1.2, 2.8) * s
	disc(model, "Bubble", size, pick(theme.buriedColors, rng), at).Transparency = 0.25
	disc(model, "Shine", size * 0.3, WHITE, at + Vector3.new(-size * 0.2, size * 0.2, 0.05))
	return nil
end

local function buildCandy(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local color = pick(theme.buriedColors, rng)
	local size = Vector3.new(rng:NextNumber(2.4, 3.8), rng:NextNumber(2, 3), FLAT) * s
	SceneryParts.Blob("Candy", size, color, tilt(at, rng:NextNumber(-0.5, 0.5)), model)
	local shine = at + Vector3.new(-size.X * 0.2, size.Y * 0.2, 0.05)
	SceneryParts.Blob("Shine", size * Vector3.new(0.3, 0.25, 1), color:Lerp(WHITE, 0.6), CFrame.new(shine), model)
	return nil
end

local function buildFleck(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local color = pick(theme.buriedColors, rng)
	local size = rng:NextNumber(0.9, 1.6) * s
	local look: SceneryParts.Look = { material = NEON }
	local frame = CFrame.new(at)
	local long = SceneryParts.Part("Fleck", Vector3.new(size * 0.28, size * 1.6, FLAT), color, frame, model, look)
	local wide = SceneryParts.Part("Fleck", Vector3.new(size * 1.6, size * 0.28, FLAT), color, frame, model, look)
	SceneryParts.Part("Core", Vector3.new(size * 0.6, size * 0.6, FLAT), color, CFrame.new(at) * DIAMOND, model, look)
	return { long, wide }
end

local function buildPod(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local angle = rng:NextNumber(-0.6, 0.6)
	local pod = SceneryParts.Blob("Pod", Vector3.new(1.8, 3, FLAT) * s, theme.glow, tilt(at, angle), model, {
		material = NEON,
		transparency = 0.15,
	})
	local capAt = at + Vector3.new(math.sin(-angle), math.cos(angle), 0) * 1.5 * s + Vector3.new(0, 0, 0.05)
	SceneryParts.Blob("Cap", Vector3.new(1.4, 0.7, FLAT) * s, theme.soil[1].color, tilt(capAt, angle), model)
	return { pod }
end

local function buildFossilCoral(model: Model, at: Vector3, s: number, theme: Theme, rng: Random): Glow
	local color = theme.glow
	for index, lean in { -0.55, 0, 0.5 } do
		local height = (if index == 2 then 4.4 else 3.2) * s
		local frame = tilt(at + Vector3.new(lean * height / 2, height / 2 - 1.6 * s, index * 0.02), -lean) * UPRIGHT
		SceneryParts.Part("Branch", Vector3.new(height, 0.7 * s, 0.7 * s), color, frame, model, DISC)
	end
	local baseAt = CFrame.new(at - Vector3.new(0, 1.8 * s, 0))
	SceneryParts.Blob("Base", Vector3.new(3, 1.1, FLAT) * s, color:Lerp(BLACK, 0.2), baseAt, model)
	local tip = pick(theme.buriedColors, rng)
	SceneryParts.Ball("Tip", 1 * s, tip, at + Vector3.new(0, 2.8 * s, 0.1), model)
	return nil
end

SceneryBuried.Builders = {
	stone = buildStone,
	root = buildRoot,
	streak = buildStreak,
	crystal = buildCrystal,
	shell = buildShell,
	spiral = buildSpiral,
	pocket = buildPocket,
	fossil = buildFossil,
	amber = buildAmber,
	bubble = buildBubble,
	candy = buildCandy,
	fleck = buildFleck,
	pod = buildPod,
	fossilcoral = buildFossilCoral,
} :: { [string]: Builder }

return SceneryBuried
