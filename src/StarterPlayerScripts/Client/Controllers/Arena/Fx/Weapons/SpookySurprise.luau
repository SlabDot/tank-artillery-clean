--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxVfx = require(script.Parent.Parent:WaitForChild("FxVfx"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

local SPECIAL = SceneryConfig.Fx.Special
local LAVENDER = Color3.fromRGB(200, 170, 255)
local GHOST_WHITE = Color3.fromRGB(240, 232, 255)
local CYAN = Color3.fromRGB(110, 240, 255)
local SPARKLES = { CYAN, Color3.fromRGB(200, 255, 255), LAVENDER }
local LINEAR = Enum.EasingStyle.Linear
local WISP_GAP = 0.06
local WISP_SECONDS = 0.5
local RING_DOTS = 28
local RING_DOT_SIZE = 1.3
-- Ghost faces ride the upper half of the ring; the lower half is under the ground.
local GHOST_ANGLES = { 15, 45, 75, 105, 135, 165 }
local EYE_SIZE = 0.45
local SPARKLE_COUNT = 8
local SPARKLE_SPEED = 16
local SPARKLE_LIFE = 0.6
local HIT_FLASH = 4
local HIT_SECONDS = 0.35
local DEFAULT_SECONDS = 1.2
local WEAPON_ID = "SpookySurprise"
local WAIL_DELAY = 0.12

local Kit: FxKitTypes.Kit = {}

local function onCircle(x: number, y: number, radius: number, degrees: number): Vector3
	local theta = math.rad(degrees)
	return FxDraw.At(x + math.cos(theta) * radius, y + math.sin(theta) * radius)
end

local function ringDots(x: number, y: number, inner: number, outer: number, seconds: number)
	local count = FxArena.Count(RING_DOTS)
	for index = 1, count do
		local degrees = 360 * index / count
		local dot = FxBlasts.GlowBall(onCircle(x, y, inner, degrees), RING_DOT_SIZE, LAVENDER, FxArena.Real(seconds) + 0.1)
		if dot then
			dot.Transparency = 0.2
			FxArena.Tween(dot, FxArena.Real(seconds), { Position = onCircle(x, y, outer, degrees) }, LINEAR)
			FxArena.Tween(dot, FxArena.Real(seconds), { Transparency = 0.7 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		end
	end
end

local function ghostFace(container: Instance, at: Vector3): { BasePart }
	local size = SPECIAL.SpookSize
	local body = SceneryParts.Blob("Ghost", Vector3.new(size * 0.8, size, size * 0.5), GHOST_WHITE, CFrame.new(at), container, {
		transparency = 0.15,
	})
	local parts: { BasePart } = { body }
	for _, side in { -1, 1 } do
		local eye = at + Vector3.new(side * size * 0.17, size * 0.12, size * 0.26)
		table.insert(parts, SceneryParts.Ball("GhostEye", EYE_SIZE, CYAN, eye, container, { material = Enum.Material.Neon }))
	end
	return parts
end

-- A little ghost rides the ring's edge outward, then dissolves into cyan sparkles where the ring ends.
local function ghostRider(x: number, y: number, degrees: number, inner: number, outer: number, seconds: number)
	local container = FxDraw.Folder()
	if not container then
		return
	end
	local from, to = onCircle(x, y, inner, degrees), onCircle(x, y, outer, degrees)
	local parts = ghostFace(container, from)
	for _, part in parts do
		FxArena.Tween(part, FxArena.Real(seconds), { Position = part.Position + (to - from) }, LINEAR)
	end
	FxDraw.Later(seconds, function()
		FxDraw.Spray(to, SPARKLE_COUNT, SPARKLES, SPARKLE_SPEED, true, SPARKLE_LIFE)
		for _, part in parts do
			FxArena.Tween(part, SPECIAL.SpookSeconds * 0.5, { Transparency = 1 })
		end
	end)
	task.delay(FxArena.Real(seconds) + SPECIAL.SpookSeconds, function()
		for _, part in parts do
			part:Destroy()
		end
	end)
end

local function ringWave(x: number, y: number, inner: number, outer: number, seconds: number)
	local centre = FxArena.World(x, y, 0)
	FxVfx.Impact(WEAPON_ID, centre, inner, 0)
	FxSound.Cue(WEAPON_ID, "Open", centre)
	FxDraw.Later(WAIL_DELAY, function()
		FxSound.Cue(WEAPON_ID, "Wail", centre)
	end)
	ringDots(x, y, inner, outer, seconds)
	for _, degrees in GHOST_ANGLES do
		ghostRider(x, y, degrees, inner, outer, seconds)
	end
end

local function edgeHit(x: number, y: number)
	local position = FxDraw.At(x, y + 1.5)
	FxSound.Cue(WEAPON_ID, "Chime", position)
	local flash = FxBlasts.GlowBall(position, 1, CYAN, HIT_SECONDS + 0.1)
	if flash then
		flash.Transparency = 0.2
		FxArena.Tween(flash, HIT_SECONDS, { Size = Vector3.one * HIT_FLASH, Transparency = 1 })
	end
	FxDraw.Spray(position, SPARKLE_COUNT, SPARKLES, SPARKLE_SPEED * 1.5, true, SPARKLE_LIFE)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind ~= "Ghost" then
		return nil
	end
	return { trailColor = LAVENDER }
end

-- Translucent wisps peel off the lantern as it floats.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Ghost" then
		return nil
	end
	local nextWisp = 0
	return {
		Step = function(elapsed: number, position: Vector3)
			if elapsed < nextWisp then
				return
			end
			nextWisp = elapsed + WISP_GAP
			local rng = FxArena.rng
			local start = position + Vector3.new(rng:NextNumber(-0.5, 0.5), rng:NextNumber(-0.5, 0.5), 0)
			local wisp = FxBlasts.GlowBall(start, 1.2, GHOST_WHITE:Lerp(LAVENDER, rng:NextNumber()), WISP_SECONDS + 0.1)
			if wisp then
				wisp.Transparency = 0.55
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
