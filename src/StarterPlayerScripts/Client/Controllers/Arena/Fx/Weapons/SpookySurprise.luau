--!strict
local RunService = game:GetService("RunService")

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local FxVfx = require("../FxVfx")
local SceneryParts = require("../SceneryParts")

local SPECIAL = SceneryConfig.Fx.Special
local LAVENDER = Color3.fromRGB(200, 170, 255)
local GHOST_WHITE = Color3.fromRGB(240, 232, 255)
local CYAN = Color3.fromRGB(110, 240, 255)
local DARK = Color3.fromRGB(40, 30, 70)
local SPARKLES = { CYAN, Color3.fromRGB(200, 255, 255), LAVENDER }
local BACK = Enum.EasingStyle.Back
local OUT = Enum.EasingDirection.Out
local WISP_GAP = 0.06
local WISP_SECONDS = 0.5
local SWAY_SPEED = 5
local SWAY_ANGLE = 0.3
local RING_DOTS = 28
local RING_DOT_SIZE = 1.3
-- Ghosts ride the upper half of the ring, swirling round it as it grows; the lower half is under the ground.
local GHOST_ANGLES = { 15, 45, 75, 105, 135, 165 }
local SWIRL = math.rad(50)
local EYE_SIZE = 0.45
local SPARKLE_COUNT = 8
local SPARKLE_SPEED = 16
local SPARKLE_LIFE = 0.6
local HIT_FLASH = 4
local HIT_SECONDS = 0.25
local DEFAULT_SECONDS = 1.2
local WEAPON_ID = "SpookySurprise"
local WAIL_DELAY = 0.12
-- The big ghost that pops out of the lantern with its mouth wide open: BOO.
local BOO_SIZE = 2.2
local BOO_RISE = 5
local BOO_POP = 0.25
local BOO_HOLD = 0.45
local BOO_FADE = 0.4
local PEEK_RISE = 3.5
local PEEK_SECONDS = 0.6
local HOME_WISPS = 6
local HOME_SECONDS = 0.7
local HOME_PITCH = 0.7

type Rider = { parts: { BasePart }, offsets: { Vector3 }, degrees: number }

local Kit: FxKitTypes.Kit = {}

local function onCircle(x: number, y: number, radius: number, degrees: number): Vector3
	local theta = math.rad(degrees)
	return FxDraw.At(x + math.cos(theta) * radius, y + math.sin(theta) * radius)
end

local function ghostFace(container: Instance, at: Vector3, size: number): { BasePart }
	local shape = Vector3.new(size * 0.8, size, size * 0.5)
	local body = SceneryParts.Blob("Ghost", shape, GHOST_WHITE, CFrame.new(at), container, {
		transparency = 0.15,
	})
	local parts: { BasePart } = { body }
	for _, side in { -1, 1 } do
		local eye = at + Vector3.new(side * size * 0.17, size * 0.12, size * 0.26)
		table.insert(parts, SceneryParts.Ball("GhostEye", EYE_SIZE * size / SPECIAL.SpookSize, DARK, eye, container))
	end
	return parts
end

-- One stepper for the whole ring: dots and ghosts spiral outward together from the hollow to the edge.
local function swirlRing(x: number, y: number, inner: number, outer: number, seconds: number)
	local container = FxDraw.Folder()
	if not container then
		return
	end
	local dots: { BasePart } = {}
	local count = FxArena.Count(RING_DOTS)
	for _ = 1, count do
		local look = { transparency = 0.25 }
		table.insert(dots, SceneryParts.Ball("RingDot", RING_DOT_SIZE, LAVENDER, FxDraw.At(x, y), container, look))
	end
	local riders: { Rider } = {}
	for _, degrees in GHOST_ANGLES do
		local parts = ghostFace(container, Vector3.zero, SPECIAL.SpookSize)
		local offsets = {}
		for _, part in parts do
			table.insert(offsets, ArenaScale.In(part.Position))
		end
		table.insert(riders, { parts = parts, offsets = offsets, degrees = degrees })
	end
	local start = FxArena.Clock()
	local connection: RBXScriptConnection? = nil
	local function finish()
		(connection :: RBXScriptConnection):Disconnect()
		for _, dot in dots do
			dot:Destroy()
		end
		for _, rider in riders do
			local to = ArenaScale.In(rider.parts[1].Position)
			FxDraw.Spray(to, SPARKLE_COUNT, SPARKLES, SPARKLE_SPEED, false, SPARKLE_LIFE)
			for _, part in rider.parts do
				FxArena.Tween(part, SPECIAL.SpookSeconds * 0.5, { Transparency = 1 })
				task.delay(SPECIAL.SpookSeconds, part.Destroy, part)
			end
		end
	end
	local function place(t: number)
		local radius = inner + (outer - inner) * t
		local turn = math.deg(SWIRL * t)
		for index, dot in dots do
			dot.Position = ArenaScale.Out(onCircle(x, y, radius, 360 * index / count + turn))
			dot.Transparency = 0.25 + 0.5 * t
		end
		for _, rider in riders do
			local center = onCircle(x, y, radius, rider.degrees + turn)
			for index, part in rider.parts do
				part.Position = ArenaScale.Out(center + rider.offsets[index])
			end
		end
	end
	place(0)
	connection = RunService.Heartbeat:Connect(function()
		local t = (FxArena.Clock() - start) / seconds
		if t >= 1 or not FxArena.active or not dots[1] or not dots[1].Parent then
			finish()
			return
		end
		place(t)
	end)
end

-- BOO: a big ghost pops out of the lantern, mouth stretching wide, rises and fades.
local function boo(centre: Vector3)
	local container = FxDraw.Folder()
	if not container then
		return
	end
	local size = SPECIAL.SpookSize * BOO_SIZE
	local seconds = BOO_POP + BOO_HOLD + BOO_FADE
	local parts = ghostFace(container, centre, size)
	local mouthAt = centre + Vector3.new(0, -size * 0.12, size * 0.27)
	local mouth = SceneryParts.Blob("GhostMouth", Vector3.new(0.2, 0.2, 0.1), DARK, CFrame.new(mouthAt), container)
	table.insert(parts, mouth)
	for _, part in parts do
		local full = ArenaScale.Unvector(part.Size)
		part.Size = ArenaScale.Vector(full * 0.1)
		FxArena.Tween(part, BOO_POP, { Size = full }, BACK, OUT)
		local rise = { Position = ArenaScale.In(part.Position) + Vector3.new(0, BOO_RISE, 0) }
		FxArena.Tween(part, BOO_HOLD + BOO_FADE, rise, nil, nil, BOO_POP)
		FxArena.Tween(part, BOO_FADE, { Transparency = 1 }, nil, nil, BOO_POP + BOO_HOLD)
		task.delay(seconds + 0.1, part.Destroy, part)
	end
	FxArena.Tween(mouth, BOO_POP, { Size = Vector3.new(size * 0.28, size * 0.36, 0.1) }, BACK, OUT, BOO_POP * 0.5)
end

-- When the ring is done, wisps drift back into the lantern's spot and wink out: the ghosts go home.
local function goHome(x: number, y: number, outer: number, delay: number)
	FxDraw.Later(delay, function()
		local centre = FxDraw.At(x, y + 1)
		for index = 1, FxArena.Count(HOME_WISPS) do
			local from = onCircle(x, y, outer * 0.6, 180 * (index - 0.5) / HOME_WISPS)
			local wisp = FxKitArt.Piece("HomeWisp", Vector3.one * 1.4, GHOST_WHITE, CFrame.new(from), HOME_SECONDS, {
				shape = Enum.PartType.Ball,
				transparency = 0.4,
			})
			if wisp then
				local goal = { Position = centre, Size = Vector3.one * 0.3, Transparency = 1 }
				FxArena.Tween(wisp, HOME_SECONDS, goal, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			end
		end
		FxDraw.Later(HOME_SECONDS, function()
			FxSound.Cue(WEAPON_ID, "Chime", centre, HOME_PITCH)
			FxDraw.Spray(centre, 6, SPARKLES, 8, true, 0.25)
		end)
	end)
end

local function ringWave(x: number, y: number, inner: number, outer: number, seconds: number)
	local centre = FxArena.World(x, y, 0)
	FxVfx.Impact(WEAPON_ID, centre, inner, 0)
	FxSound.Cue(WEAPON_ID, "Open", centre)
	FxDraw.Later(WAIL_DELAY, function()
		FxSound.Cue(WEAPON_ID, "Wail", centre)
	end)
	boo(FxDraw.At(x, y + SPECIAL.SpookSize))
	swirlRing(x, y, inner, outer, seconds)
	goHome(x, y, outer, seconds + SPECIAL.SpookSeconds * 0.5)
end

-- The tank the edge passes gets a ghost peeking up out of it and a cold cyan flash.
local function edgeHit(x: number, y: number)
	local position = FxDraw.At(x, y + 1.5)
	FxSound.Cue(WEAPON_ID, "Chime", position)
	local flash = FxBlasts.GlowBall(position, 1, CYAN, HIT_SECONDS + 0.05)
	if flash then
		flash.Transparency = 0.2
		FxArena.Tween(flash, HIT_SECONDS, { Size = Vector3.one * HIT_FLASH, Transparency = 1 })
	end
	FxDraw.Spray(position, SPARKLE_COUNT, SPARKLES, SPARKLE_SPEED * 1.5, true, 0.3)
	local container = FxDraw.Folder()
	if not container then
		return
	end
	for _, part in ghostFace(container, position, SPECIAL.SpookSize * 0.8) do
		local peek = { Position = ArenaScale.In(part.Position) + Vector3.new(0, PEEK_RISE, 0) }
		FxArena.Tween(part, PEEK_SECONDS, peek, BACK, OUT)
		FxArena.Tween(part, PEEK_SECONDS * 0.5, { Transparency = 1 }, nil, nil, PEEK_SECONDS * 0.5)
		task.delay(PEEK_SECONDS + 0.1, part.Destroy, part)
	end
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind ~= "Ghost" then
		return nil
	end
	return { trailColor = LAVENDER, spin = 0 }
end

-- The lantern sways as it floats and translucent wisps peel off it.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Ghost" then
		return nil
	end
	local nextWisp = 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if body then
				local sway = CFrame.Angles(0, 0, math.sin(elapsed * SWAY_SPEED) * SWAY_ANGLE)
				body:PivotTo(CFrame.new(ArenaScale.Out(position)) * sway)
			end
			if elapsed < nextWisp then
				return
			end
			nextWisp = elapsed + WISP_GAP
			local rng = FxArena.rng
			local start = position + Vector3.new(rng:NextNumber(-0.5, 0.5), rng:NextNumber(-0.5, 0.5), 0)
			local color = GHOST_WHITE:Lerp(LAVENDER, rng:NextNumber())
			local wisp = FxKitArt.Piece("Wisp", Vector3.one * 1.2, color, CFrame.new(start), WISP_SECONDS, {
				shape = Enum.PartType.Ball,
				transparency = 0.55,
			})
			if wisp then
				local goal = { Position = start + Vector3.new(0, 1.5, 0), Size = Vector3.one * 2.4, Transparency = 1 }
				FxArena.Tween(wisp, WISP_SECONDS, goal)
			end
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y = FxDraw.Number(data.x), FxDraw.Number(data.y)
	local fx = data.fx
	if not x or not y or type(fx) ~= "table" then
		return
	end
	local ring = fx.ring
	if type(ring) == "table" then
		local inner, outer = FxDraw.Number(ring.inner), FxDraw.Number(ring.outer)
		if inner and outer then
			ringWave(x, y, inner, outer, FxDraw.Number(ring.seconds) or DEFAULT_SECONDS)
		end
	elseif fx.spook then
		edgeHit(x, y)
	end
end

function Kit.Quiet(): boolean
	return true
end

return Kit
