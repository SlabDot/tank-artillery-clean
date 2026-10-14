--!strict

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local ArenaScale = require("./ArenaScale")
local FxArena = require("./FxArena")
local FxQuality = require("./FxQuality")
local SceneryParts = require("./SceneryParts")

local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"
local ANCHOR_SIZE = Vector3.one * 0.2
local WHITE = Color3.new(1, 1, 1)
local NO_SPIN = NumberRange.new(0)

export type Burst = {
	color: ColorSequence,
	size: NumberSequence,
	transparency: NumberSequence,
	lifetime: NumberRange,
	speed: NumberRange,
	spread: Vector2,
	acceleration: Vector3?,
	drag: number?,
	rotation: NumberRange?,
	rotSpeed: NumberRange?,
}

type Slot = { anchor: Part, emitter: ParticleEmitter, freeAt: number }

-- One-shot smoke and dust puffs share a capped set of emitters. A slot is only reused once
-- its last particles have died, because changing an emitter's properties restyles live particles.
local FxBursts = {}

local slots: { Slot } = {}
local folder: Folder? = nil

local function newSlot(parent: Folder): Slot
	local anchor = SceneryParts.Part("Emitter", ANCHOR_SIZE, WHITE, CFrame.identity, parent, { transparency = 1 })
	local emitter = Instance.new("ParticleEmitter")
	emitter.Rate = 0
	emitter.EmissionDirection = Enum.NormalId.Front
	emitter.Texture = SMOKE_TEXTURE
	emitter.Parent = anchor
	return { anchor = anchor, emitter = emitter, freeAt = 0 }
end

local function freeSlot(now: number): Slot?
	for _, slot in slots do
		if slot.freeAt <= now then
			return slot
		end
	end
	local parent = folder
	if not parent or #slots >= FxArena.Count(SceneryConfig.Fx.Limits.BurstEmitters) then
		return nil
	end
	local slot = newSlot(parent)
	table.insert(slots, slot)
	return slot
end

local function drawnSize(size: NumberSequence): NumberSequence
	local scale = ArenaScale.scale
	local points = {}
	for _, point in size.Keypoints do
		table.insert(points, NumberSequenceKeypoint.new(point.Time, point.Value * scale, point.Envelope * scale))
	end
	return NumberSequence.new(points)
end

-- Bursts are given full size (ArenaScale) and drawn shrunk.
local function style(emitter: ParticleEmitter, burst: Burst)
	local scale = ArenaScale.scale
	emitter.Color = burst.color
	emitter.Size = if scale == 1 then burst.size else drawnSize(burst.size)
	emitter.Transparency = burst.transparency
	emitter.Lifetime = burst.lifetime
	emitter.Speed = NumberRange.new(burst.speed.Min * scale, burst.speed.Max * scale)
	emitter.SpreadAngle = burst.spread
	emitter.Acceleration = ArenaScale.Vector(burst.acceleration or Vector3.zero)
	emitter.Drag = burst.drag or 0
	emitter.Rotation = burst.rotation or NO_SPIN
	emitter.RotSpeed = burst.rotSpeed or NO_SPIN
end

function FxBursts.Reset(parent: Folder?)
	table.clear(slots)
	folder = parent
end

function FxBursts.Emit(position: Vector3, count: number, burst: Burst, direction: Vector3?)
	if not FxQuality.EffectsOn() then
		return
	end
	local now = os.clock()
	local slot = freeSlot(now)
	if not slot then
		return
	end
	local at = if direction then CFrame.lookAt(position, position + direction) else CFrame.new(position)
	slot.anchor.CFrame = ArenaScale.OutFrame(at)
	style(slot.emitter, burst)
	slot.emitter:Emit(FxArena.Count(count))
	slot.freeAt = now + burst.lifetime.Max
end

return FxBursts
