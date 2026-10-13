--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local FxMover = require("./FxMover")
local FxQuality = require("./FxQuality")
local FxSound = require("./FxSound")
local AlwaysDrawn = require("./AlwaysDrawn")
local SceneryContext = require("./SceneryContext")
local SceneryParts = require("./SceneryParts")

local ANIMALS = SceneryConfig.Scenery.Animals
local PLACE_TRIES_PER_ANIMAL = 6
local STEEP_PROBE = 3

type Piece = { part: BasePart, offset: CFrame }

type Animal = {
	kind: string,
	model: Model,
	pieces: { Piece },
	x: number,
	z: number,
	height: number,
	halfLength: number,
	position: Vector3,
	look: CFrame,
	velocity: Vector3,
	spin: Vector3,
	age: number,
	bounces: number,
	flying: boolean,
}

local SceneryAnimals = {}

local log = Log.new("SceneryAnimals")
local animals: { Animal } = {}
local heights: Terrain.Heights = {}
local origin = Vector3.zero
local rng = Random.new()

local function templates(): { Model }
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Animals")
	local list = {}
	if not folder then
		log:WarnOnce("Animals", "ReplicatedStorage.Assets.Animals is missing: the arena has no animals")
		return list
	end
	for _, child in folder:GetChildren() do
		if child:IsA("Model") then
			table.insert(list, child)
		end
	end
	table.sort(list, function(a, b)
		return a.Name < b.Name
	end)
	return list
end

local function pick(list: { Model }, random: Random): Model
	local cow = nil
	for _, template in list do
		if template.Name == "Cow" then
			cow = template
		end
	end
	if cow and random:NextNumber() < ANIMALS.CowShare then
		return cow
	end
	return list[random:NextInteger(1, #list)]
end

local function isClear(placed: { number }, avoid: { number }, x: number): boolean
	local rise = Terrain.HeightAt(heights, x + STEEP_PROBE) - Terrain.HeightAt(heights, x - STEEP_PROBE)
	if math.abs(rise) > math.tan(ANIMALS.MaxTilt) * STEEP_PROBE * 2 then
		return false
	end
	for _, other in placed do
		if math.abs(other - x) < ANIMALS.MinGap then
			return false
		end
	end
	for _, tankX in avoid do
		if math.abs(tankX - x) < ANIMALS.TankClearance then
			return false
		end
	end
	return true
end

-- Feet at both ends of the body rest on the ground: the body follows the line between them.
local function stance(x: number, halfLength: number): (number, number)
	local back, front = Terrain.HeightAt(heights, x - halfLength), Terrain.HeightAt(heights, x + halfLength)
	local tilt = math.clamp(math.atan2(front - back, halfLength * 2), -ANIMALS.MaxTilt, ANIMALS.MaxTilt)
	return (back + front) / 2 - ANIMALS.Sink, tilt
end

local function frameOf(x: number, z: number, halfLength: number, look: CFrame): (Vector3, CFrame)
	local y, tilt = stance(x, halfLength)
	local position = origin + Vector3.new(x, y, z)
	return position, CFrame.new(position) * CFrame.Angles(0, 0, tilt) * look
end

local function pose(animal: Animal, frame: CFrame)
	for _, piece in animal.pieces do
		FxMover.Queue(piece.part, frame * piece.offset)
	end
end

local function spawn(template: Model, folder: Folder, x: number, random: Random)
	local model = template:Clone()
	local kindScale = ANIMALS.KindScale[template.Name] or 1
	model:ScaleTo(ANIMALS.Scale * kindScale * random:NextNumber(ANIMALS.ScaleJitterMin, ANIMALS.ScaleJitterMax))
	local pivot = model:GetPivot()
	local pieces: { Piece } = {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			table.insert(pieces, { part = part, offset = pivot:ToObjectSpace(part.CFrame) })
		end
	end
	local _, size = model:GetBoundingBox()
	local facing = if random:NextNumber() < 0.5 then 0 else math.pi
	local look = CFrame.Angles(0, facing, 0)
	local z = random:NextNumber(ANIMALS.ZMin, ANIMALS.ZMax)
	local halfLength = size.X / 2
	local position, frame = frameOf(x, z, halfLength, look)
	model:PivotTo(frame)
	model.Parent = folder
	for _, piece in pieces do
		if piece.part:IsA("MeshPart") and piece.part.Transparency < 1 then
			AlwaysDrawn.Adopt(piece.part)
		end
	end
	table.insert(animals, {
		kind = template.Name,
		model = model,
		pieces = pieces,
		x = x,
		z = z,
		height = size.Y,
		halfLength = halfLength,
		position = position,
		look = look,
		velocity = Vector3.zero,
		spin = Vector3.zero,
		age = 0,
		bounces = 0,
		flying = false,
	})
end

function SceneryAnimals.Build(context: SceneryContext.Context, terrainHeights: Terrain.Heights, avoid: { number }, seed: number)
	heights = terrainHeights
	origin = context.origin
	local list = templates()
	if #list == 0 then
		return
	end
	-- Its own stream, so adding animals never reshuffles the rest of the scenery.
	local random = Random.new(seed + ANIMALS.SeedSalt)
	local folder = SceneryParts.Folder("Animals", context.root)
	local count = FxQuality.Count(context.quality, ANIMALS.Count)
	local placed: { number } = {}
	local tries = 0
	while #placed < count and tries < count * PLACE_TRIES_PER_ANIMAL do
		tries += 1
		local x = random:NextNumber(ANIMALS.EdgeMargin, context.width - ANIMALS.EdgeMargin)
		if isClear(placed, avoid, x) then
			table.insert(placed, x)
			spawn(pick(list, random), folder, x, random)
		end
	end
end

local function fling(animal: Animal, awayX: number, strength: number)
	local direction = if awayX == 0 then (if rng:NextNumber() < 0.5 then -1 else 1) else math.sign(awayX)
	local speed = ANIMALS.FlingSpeedMin + (ANIMALS.FlingSpeedMax - ANIMALS.FlingSpeedMin) * strength
	local lift = ANIMALS.FlingLiftMin + (ANIMALS.FlingLiftMax - ANIMALS.FlingLiftMin) * strength
	animal.flying = true
	animal.velocity = Vector3.new(direction * speed, lift, rng:NextNumber(0, ANIMALS.FlingTowardCamera))
	local spin = ANIMALS.Spin
	animal.spin = Vector3.new(rng:NextNumber(-spin, spin), rng:NextNumber(-spin, spin), -direction * spin)
end

-- Purely cosmetic: every client flings from the same broadcast blast, and the tumble only has to look right.
function SceneryAnimals.Blast(x: number, y: number, radius: number)
	if radius <= 0 then
		return
	end
	local reach = radius * ANIMALS.FlingReachScale + ANIMALS.FlingReachPad
	local flung: Vector3? = nil
	local voiced: { [string]: boolean } = {}
	local voices = 0
	for _, animal in animals do
		local relative = animal.position - origin
		local distance = Vector2.new(relative.X - x, relative.Y + animal.height / 2 - y).Magnitude
		if not animal.flying and distance <= reach then
			fling(animal, relative.X - x, 1 - distance / reach)
			flung = flung or animal.position
			local voice = ANIMALS.Voices[animal.kind] or ANIMALS.DefaultVoice
			if not voiced[voice] and voices < ANIMALS.MaxVoices then
				voiced[voice], voices = true, voices + 1
				FxSound.Play(voice, animal.position, { PlaybackSpeed = rng:NextNumber(1.05, 1.35) })
			end
		end
	end
	if flung then
		FxSound.Play("Animal_Fling", flung, { PlaybackSpeed = rng:NextNumber(0.95, 1.1) })
	end
end

-- A tank driving into an animal tosses it the way the tank is going (`dx`, the tank's movement this frame).
function SceneryAnimals.Bump(x: number, halfWidth: number, dx: number)
	for _, animal in animals do
		if not animal.flying and math.abs(animal.x - x) < animal.halfLength + halfWidth then
			fling(animal, dx, ANIMALS.BumpStrength)
			FxSound.Play(ANIMALS.Voices[animal.kind] or ANIMALS.DefaultVoice, animal.position, {
				PlaybackSpeed = rng:NextNumber(1.05, 1.35),
			})
		end
	end
end

-- Ground a blast raised or lowered without flinging anything (a mound, a far crater edge) re-seats the animals on it.
function SceneryAnimals.Settle()
	for _, animal in animals do
		if not animal.flying then
			local position, frame = frameOf(animal.x, animal.z, animal.halfLength, animal.look)
			animal.position = position
			pose(animal, frame)
		end
	end
end

local function tumble(animal: Animal, dt: number): boolean
	animal.age += dt
	local velocity = animal.velocity - Vector3.new(0, ANIMALS.Gravity * dt, 0)
	local position = animal.position + velocity * dt
	local relative = position - origin
	local ground = Terrain.HeightAt(heights, relative.X)
	if velocity.Y < 0 and relative.Y <= ground and relative.X > 0 and relative.X < Terrain.Width(heights) then
		animal.bounces += 1
		if animal.bounces > ANIMALS.Bounces then
			return false
		end
		velocity = Vector3.new(velocity.X * ANIMALS.BounceKeep, -velocity.Y * ANIMALS.BounceKeep, velocity.Z)
		position = Vector3.new(position.X, origin.Y + ground, position.Z)
	end
	animal.velocity, animal.position = velocity, position
	local spin = animal.spin * animal.age
	pose(animal, CFrame.new(position) * CFrame.Angles(spin.X, spin.Y, spin.Z) * animal.look)
	return animal.age < ANIMALS.FlightLife
end

-- Runs every frame, not on the scenery's slower tick, so a flung animal flies smoothly. True when one moved.
function SceneryAnimals.Step(dt: number): boolean
	local moved = false
	for index = #animals, 1, -1 do
		local animal = animals[index]
		if animal.flying then
			moved = true
			if not tumble(animal, dt) then
				animal.model:Destroy()
				table.remove(animals, index)
			end
		end
	end
	return moved
end

function SceneryAnimals.Clear()
	table.clear(animals)
	heights = {}
end

return SceneryAnimals
