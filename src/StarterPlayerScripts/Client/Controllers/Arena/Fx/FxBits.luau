--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Match.Terrain)
local FxArena = require(script.Parent:WaitForChild("FxArena"))
local FxMover = require(script.Parent:WaitForChild("FxMover"))
local FxPartPool = require(script.Parent:WaitForChild("FxPartPool"))

local FX = SceneryConfig.Fx
local FADE_SECONDS = 0.35
local SPIN = 9

type Bit = {
	part: Part,
	position: Vector3,
	velocity: Vector3,
	gravity: number,
	age: number,
	life: number,
	spinX: number,
	spinY: number,
	grounded: boolean,
	resting: boolean,
}

export type Launch = {
	position: Vector3,
	velocity: Vector3,
	size: Vector3,
	color: Color3,
	life: number,
	gravity: number,
	neon: boolean,
	grounded: boolean,
}

local FxBits = {}

local bits: { Bit } = {}
local pool: FxPartPool.Pool? = nil

local function retire(index: number)
	local bit = bits[index]
	local owner = pool
	if owner then
		FxPartPool.Give(owner, bit.part)
	end
	table.remove(bits, index)
end

local function land(bit: Bit)
	bit.velocity = Vector3.zero
	bit.grounded = false
	bit.resting = true
	bit.life = math.min(bit.life, bit.age + FADE_SECONDS)
	FxMover.Queue(bit.part, CFrame.new(bit.position))
end

local function fly(bit: Bit, dt: number)
	local velocity = bit.velocity - Vector3.new(0, bit.gravity * dt, 0)
	local position = bit.position + velocity * dt
	local relative = position - FxArena.origin
	if bit.grounded and velocity.Y < 0 and relative.Y <= Terrain.HeightAt(FxArena.heights, relative.X) then
		bit.position = Vector3.new(position.X, bit.position.Y, position.Z)
		land(bit)
		return
	end
	bit.velocity, bit.position = velocity, position
	FxMover.Queue(bit.part, CFrame.new(position) * CFrame.Angles(bit.spinX * bit.age, bit.spinY * bit.age, 0))
end

function FxBits.Reset(folder: Folder?)
	table.clear(bits)
	pool = if folder then FxPartPool.new(folder, "Bit") else nil
end

function FxBits.Spawn(launch: Launch)
	local owner = pool
	if not owner or #bits >= FxArena.Count(FX.Limits.BitBudget) then
		return
	end
	local material = if launch.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	local part =
		FxPartPool.Take(owner, CFrame.new(launch.position), launch.size, launch.color, material, Enum.PartType.Block)
	local rng = FxArena.rng
	table.insert(bits, {
		part = part,
		position = launch.position,
		velocity = launch.velocity,
		gravity = launch.gravity,
		age = 0,
		life = launch.life,
		spinX = rng:NextNumber(-SPIN, SPIN),
		spinY = rng:NextNumber(-SPIN, SPIN),
		grounded = launch.grounded,
		resting = false,
	})
end

function FxBits.Step(dt: number)
	if os.clock() < FxArena.slowUntil then
		dt *= FX.Camera.SlowMoScale
	end
	for index = #bits, 1, -1 do
		local bit = bits[index]
		bit.age += dt
		if bit.age >= bit.life then
			retire(index)
			continue
		end
		if not bit.resting then
			fly(bit, dt)
		end
		local remaining = bit.life - bit.age
		if remaining < FADE_SECONDS then
			bit.part.Transparency = 1 - remaining / FADE_SECONDS
		end
	end
end

return FxBits
