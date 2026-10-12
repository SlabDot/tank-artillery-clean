--!strict
-- The paid skins' extras on a built TankModel (SkinFlairConfig): parts that sway, flap, wobble or open their jaw,
-- parts that glow, and the burst a shot throws from the barrel, made with the weapons' own effect kits.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkinFlairConfig = require(ReplicatedStorage.Shared.Config.Cosmetics.SkinFlairConfig)
local Fx = script.Parent.Parent:WaitForChild("Fx")
local FxArena = require(Fx:WaitForChild("FxArena"))
local FxBits = require(Fx:WaitForChild("FxBits"))
local FxBursts = require(Fx:WaitForChild("FxBursts"))
local FxLabels = require(Fx:WaitForChild("FxLabels"))

local MUZZLE = SkinFlairConfig.Muzzle
local AXES = { X = Vector3.xAxis, Y = Vector3.yAxis, Z = Vector3.zAxis }

type Piece = { part: BasePart, offset: CFrame }
type Mover = { index: number, move: SkinFlairConfig.Move, hinge: Vector3, phase: number }
type Glower = {
	glow: SkinFlairConfig.Glow,
	parts: { BasePart },
	transparency: { number },
	colors: { Color3 },
}

export type State = {
	movers: { Mover },
	glowers: { Glower },
	deltas: { [number]: CFrame },
	muzzle: SkinFlairConfig.MuzzleKind?,
	resting: boolean,
	sneezeAt: number?,
	windup: number,
}

local SkinFlair = {}

-- The point on the part's bounds in the model's own space (cannon along +X) named by `side`, e.g. (1, 0, 0) for
-- the end nearest the front. Bounds, not the part's own axes, since meshes and unions come in turned.
local function hingeOf(piece: Piece, side: Vector3?): Vector3
	if not side then
		return piece.offset.Position
	end
	local half = piece.part.Size / 2
	local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, x in { -1, 1 } do
		for _, y in { -1, 1 } do
			for _, z in { -1, 1 } do
				local point = piece.offset:PointToWorldSpace(half * Vector3.new(x, y, z))
				low, high = low:Min(point), high:Max(point)
			end
		end
	end
	return (low + high) / 2 + side * (high - low) / 2
end

local function byName(rig: { Piece }, name: string): (number?, Piece?)
	for index, piece in rig do
		if piece.part.Name == name then
			return index, piece
		end
	end
	return nil, nil
end

-- Matching parts sort front to back, so a chase runs along the tank.
local function matching(rig: { Piece }, pattern: string): { BasePart }
	local list = {}
	for _, piece in rig do
		if string.find(piece.part.Name, pattern) then
			table.insert(list, piece)
		end
	end
	table.sort(list, function(a, b)
		return a.offset.Position.X > b.offset.Position.X
	end)
	local parts = {}
	for _, piece in list do
		table.insert(parts, piece.part)
	end
	return parts
end

-- `rig` is TankModel's rig: each part with its offset in the model's own space.
function SkinFlair.Rig(skinId: string, rig: { any }): State?
	local flair = SkinFlairConfig.Skins[skinId]
	if not flair then
		return nil
	end
	local state: State = { movers = {}, glowers = {}, deltas = {}, muzzle = flair.muzzle, resting = true, windup = 0 }
	local moves: { SkinFlairConfig.Move } = flair.moves or {}
	local glows: { SkinFlairConfig.Glow } = flair.glows or {}
	for order, move in moves do
		local index, piece = byName(rig, move.part)
		if index and piece then
			table.insert(state.movers, { index = index, move = move, hinge = hingeOf(piece, move.hinge), phase = order * 1.7 })
		end
	end
	for _, glow in glows do
		local parts = matching(rig, glow.pattern)
		if #parts > 0 then
			local glower: Glower = { glow = glow, parts = parts, transparency = {}, colors = {} }
			for index, part in parts do
				glower.transparency[index] = part.Transparency
				glower.colors[index] = part.Color
			end
			table.insert(state.glowers, glower)
		end
	end
	return state
end

local function jawSnap(firedAt: number?, now: number): number
	if not firedAt then
		return 0
	end
	local t = now - firedAt
	local opening, holding = SkinFlairConfig.JawOpenSeconds, SkinFlairConfig.JawHoldSeconds
	if t < opening then
		return t / opening
	elseif t < opening + holding then
		return 1
	end
	local closing = (t - opening - holding) / SkinFlairConfig.JawCloseSeconds
	return if closing >= 1 then 0 else 1 - closing * closing
end

local function jawOpen(state: State, firedAt: number?, now: number): number
	local sneezeAt = state.sneezeAt
	if not sneezeAt then
		return jawSnap(firedAt, now)
	end
	local t = now - sneezeAt
	if t < state.windup then
		local progress = t / math.max(state.windup, 1e-3)
		return SkinFlairConfig.InhaleOpen * progress * progress
	end
	local open = jawSnap(sneezeAt + state.windup, now)
	if t - state.windup < SkinFlairConfig.JawOpenSeconds then
		local inhale = SkinFlairConfig.InhaleOpen
		return inhale + (SkinFlairConfig.SneezeOpen - inhale) * open
	elseif open == 0 then
		state.sneezeAt = nil
	end
	return open * SkinFlairConfig.SneezeOpen
end

-- True when the skin has jaws to play it with.
function SkinFlair.HasJaw(state: State): boolean
	for _, mover in state.movers do
		if mover.move.motion == "Jaw" then
			return true
		end
	end
	return false
end

-- The mouth opens slowly over `windup`, then snaps wide and closes, in place of the shot's own snap.
function SkinFlair.Sneeze(state: State, now: number, windup: number)
	state.sneezeAt = now
	state.windup = windup
end

local function angleOf(state: State, mover: Mover, now: number, firedAt: number?): number
	local move = mover.move
	if move.motion == "Jaw" then
		return move.degrees * jawOpen(state, firedAt, now)
	end
	local t = now * (move.speed or 1) + mover.phase
	return move.degrees * (math.sin(t) + 0.3 * math.sin(t * 2.3))
end

local function rotation(state: State, mover: Mover, now: number, firedAt: number?): CFrame
	local move = mover.move
	local angle = math.rad(angleOf(state, mover, now, firedAt))
	if move.motion == "Wobble" then
		local t = now * (move.speed or 1) + mover.phase
		local cross = math.rad(move.degrees * math.cos(t * 0.8))
		return CFrame.fromAxisAngle(AXES[move.axis], angle) * CFrame.Angles(cross * 0.6, 0, cross * 0.4)
	end
	return CFrame.fromAxisAngle(AXES[move.axis], angle)
end

local function paintGlow(glower: Glower, now: number)
	local glow = glower.glow
	local count = #glower.parts
	for index, part in glower.parts do
		local base = glower.transparency[index]
		if glow.effect == "Chase" then
			local lit = (now * glow.speed - index) % count < 1.5
			part.Transparency = if lit then base else base + (1 - base) * glow.low
		elseif glow.effect == "Pulse" then
			local wave = (math.sin(now * glow.speed + index) + 1) / 2
			part.Transparency = base + (1 - base) * glow.low * wave
		elseif glow.effect == "Flicker" then
			local colors = glow.colors or { glower.colors[index] }
			local heat = (math.noise(now * glow.speed, index * 3.1) + 1) / 2
			part.Color = colors[1]:Lerp(colors[#colors], 1 - heat)
		else
			local colors = glow.colors or { glower.colors[index] }
			local at = (now * glow.speed + index * 0.5) % #colors
			local from = colors[math.floor(at) + 1]
			local to = colors[math.floor(at + 1) % #colors + 1]
			part.Color = from:Lerp(to, at % 1)
		end
	end
end

local function rest(state: State)
	if state.resting then
		return
	end
	state.resting = true
	table.clear(state.deltas)
	for _, glower in state.glowers do
		for index, part in glower.parts do
			part.Transparency = glower.transparency[index]
			part.Color = glower.colors[index]
		end
	end
end

-- Fills `state.deltas` with each moving part's turn about its hinge, in the model's own space, and lights the glows.
-- A wreck rests everything where it was authored.
function SkinFlair.Step(state: State, now: number, firedAt: number?, alive: boolean)
	if not alive then
		rest(state)
		return
	end
	state.resting = false
	for _, mover in state.movers do
		state.deltas[mover.index] = CFrame.new(mover.hinge) * rotation(state, mover, now, firedAt) * CFrame.new(-mover.hinge)
	end
	for _, glower in state.glowers do
		paintGlow(glower, now)
	end
end

local function between(range: { number }): number
	return FxArena.rng:NextNumber(range[1], range[2])
end

local function cannonSmoke(tip: Vector3, direction: Vector3)
	local spec = MUZZLE.CannonSmoke
	FxBursts.Emit(tip, spec.puffs, {
		color = ColorSequence.new(spec.color),
		size = FxArena.Fade(spec.size, spec.size * 4),
		transparency = FxArena.Fade(0.15, 1),
		lifetime = NumberRange.new(0.9, 1.8),
		speed = NumberRange.new(3, 9),
		spread = Vector2.new(40, 40),
		acceleration = Vector3.new(FxArena.wind * 0.4, 2.5, 0),
		drag = 2.5,
		rotation = NumberRange.new(0, 360),
		rotSpeed = NumberRange.new(-30, 30),
	}, direction)
	FxLabels.Ring(tip, {
		from = spec.size,
		to = spec.size * 6,
		color = spec.color,
		seconds = 0.45,
		thickness = 4,
		delay = 0,
	})
end

local function scatter(tip: Vector3, direction: Vector3, count: number, spec: any, makeSize: () -> Vector3, neon: boolean)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(count) do
		local spread = Vector3.new(rng:NextNumber(-0.7, 0.7), rng:NextNumber(-0.4, 0.9), rng:NextNumber(-0.4, 0.4))
		FxBits.Spawn({
			position = tip,
			velocity = (direction + spread).Unit * between(spec.speed),
			size = makeSize(),
			color = FxArena.Pick(spec.colors),
			life = between(spec.life),
			gravity = spec.gravity,
			neon = neon,
			grounded = true,
		})
	end
end

local function squareSmoke(tip: Vector3, direction: Vector3)
	local spec = MUZZLE.SquareSmoke
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(spec.cubes) do
		local side = between(spec.size)
		FxBits.Spawn({
			position = tip + Vector3.new(rng:NextNumber(-0.6, 0.6), rng:NextNumber(-0.4, 0.6), 0),
			velocity = direction * rng:NextNumber(2, 7) + Vector3.new(FxArena.wind * 0.3, spec.rise, 0),
			size = Vector3.one * side,
			color = spec.color,
			life = between(spec.life),
			gravity = 0,
			neon = false,
			grounded = false,
		})
	end
end

-- The skin's own burst at the barrel, on top of the weapon's muzzle flash. Only for tanks in the arena's world.
function SkinFlair.Fire(state: State, tip: Vector3?, direction: Vector3?)
	local kind = state.muzzle
	if not kind or not tip or not direction or not FxArena.active then
		return
	end
	if kind == "CannonSmoke" then
		cannonSmoke(tip, direction)
	elseif kind == "Confetti" then
		scatter(tip, direction, MUZZLE.Confetti.pieces, MUZZLE.Confetti, function()
			return Vector3.new(FxArena.rng:NextNumber(0.35, 0.6), 0.06, FxArena.rng:NextNumber(0.25, 0.45))
		end, false)
	elseif kind == "SquareSmoke" then
		squareSmoke(tip, direction)
	else
		scatter(tip, direction, MUZZLE.Embers.sparks, MUZZLE.Embers, function()
			return Vector3.one * FxArena.rng:NextNumber(0.2, 0.4)
		end, true)
	end
end

return SkinFlair
