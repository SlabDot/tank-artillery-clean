--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local FxArena = require(script.Parent.Parent.FxArena)
local FxCamera = require(script.Parent.Parent.FxCamera)
local FxDraw = require(script.Parent.Parent.FxDraw)
local FxKitArt = require(script.Parent.Parent.FxKitArt)
local FxKitTypes = require(script.Parent.Parent.FxKitTypes)
local FxSound = require(script.Parent.Parent.FxSound)

local WEAPON_ID = "Doomsday"
local HOT = Color3.fromRGB(255, 236, 170)
local FIRE = Color3.fromRGB(255, 140, 40)
local GLOW = Color3.fromRGB(255, 96, 24)
local SMOKE = Color3.fromRGB(64, 52, 50)
local EMBERS = { HOT, FIRE, GLOW }
local FLAME_EVERY = 0.035
local FLAME_SIZE = 2.2
local FLAME_SECONDS = 0.35
local PULSE_SPEED = 9
local BEEP_LEAD = 1.4
local BEEP_GAP_SLOW = 0.32
local BEEP_GAP_FAST = 0.07
local FALL_CUE_LEAD = 0.9
local PUSH_LEAD = 0.9
local PUSH_WIDTH = 110
local CLOUD_SECONDS = 2.8
local CLOUD_HEIGHT = 1.7
local CLOUD_CAP_PUFFS = 7
local STEM_PUFFS = 5
local PULLBACK_WIDTH_PER_RADIUS = 9
local PULLBACK_MIN_WIDTH = 150
local PULLBACK_SECONDS = 2.4
local SKIRT_PUFFS = 6
local AFTERSHOCK_DELAY = 0.4

local Kit: FxKitTypes.Kit = {}

local function neonParts(body: Model): { BasePart }
	local parts = {}
	for _, part in body:GetDescendants() do
		if part:IsA("BasePart") and part.Material == Enum.Material.Neon then
			table.insert(parts, part)
		end
	end
	return parts
end

local function flame(position: Vector3)
	local piece = FxKitArt.Piece("DoomFlame", Vector3.one * FLAME_SIZE, FIRE, CFrame.new(position), FLAME_SECONDS, {
		material = Enum.Material.Neon,
		shape = Enum.PartType.Ball,
	})
	if piece then
		FxArena.Tween(piece, FLAME_SECONDS, { Size = Vector3.one * FLAME_SIZE * 2.2, Transparency = 1, Color = GLOW })
	end
end

-- Falls trailing fire with its glow pulsing; beeps quicken toward the ground and the camera leans in.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Shell" or info.resting then
		return nil
	end
	local last = info.samples[#info.samples]
	local landing = FxArena.World(last[1], last[2], 0)
	local glow: { BasePart } = {}
	local found = false
	local nextFlame, nextBeep = 0, info.flight - BEEP_LEAD
	local pushed, whistled = false, false
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if body and not found then
				found = true
				glow = neonParts(body)
			end
			local pulse = (math.sin(elapsed * PULSE_SPEED) + 1) / 2
			for _, part in glow do
				part.Color = GLOW:Lerp(HOT, pulse)
			end
			if elapsed >= nextFlame then
				nextFlame = elapsed + FLAME_EVERY
				flame(position)
			end
			local remaining = info.flight - elapsed
			if elapsed >= nextBeep and remaining > 0 then
				local urgency = 1 - math.clamp(remaining / BEEP_LEAD, 0, 1)
				nextBeep = elapsed + BEEP_GAP_SLOW + (BEEP_GAP_FAST - BEEP_GAP_SLOW) * urgency
				FxSound.Cue(WEAPON_ID, "Beep", position, 1 + urgency * 0.5)
			end
			if not whistled and remaining <= FALL_CUE_LEAD then
				whistled = true
				FxSound.Cue(WEAPON_ID, "Fall", position)
			end
			if not pushed and remaining <= PUSH_LEAD then
				pushed = true
				FxCamera.Frame(landing, PUSH_WIDTH, remaining + 0.15)
			end
		end,
	}
end

local function mushroom(x: number, y: number, radius: number)
	local base = FxDraw.At(x, y)
	local top = base + Vector3.new(0, radius * CLOUD_HEIGHT, 0)
	for index = 1, STEM_PUFFS do
		local share = index / STEM_PUFFS
		FxDraw.Later(index * 0.04, function()
			local sizes = Vector2.new(radius * 0.3, radius * (0.6 - share * 0.2))
			FxKitArt.Billow(base, base:Lerp(top, share * 0.9), sizes, HOT, SMOKE, CLOUD_SECONDS)
		end)
	end
	FxDraw.Later(0.12, function()
		FxKitArt.Billow(base, top, Vector2.new(radius * 0.5, radius * 1.1), HOT, SMOKE, CLOUD_SECONDS)
		for index = 1, CLOUD_CAP_PUFFS do
			local theta = (index - 1) / CLOUD_CAP_PUFFS * math.pi * 2
			local offset = Vector3.new(math.cos(theta) * radius * 0.8, math.sin(theta) * radius * 0.28, 0)
			FxKitArt.Billow(base, top + offset, Vector2.new(radius * 0.3, radius * 0.7), FIRE, SMOKE, CLOUD_SECONDS)
		end
	end)
end

local function skirt(x: number, radius: number)
	for index = 1, SKIRT_PUFFS do
		local side = if index % 2 == 0 then 1 else -1
		local spotX = x + side * radius * (0.4 + math.floor((index - 1) / 2) * 0.45)
		local ground = FxDraw.At(spotX, Terrain.HeightAt(FxArena.heights, spotX))
		FxKitArt.Smoke(ground, 4, SMOKE, radius / 8)
	end
end

-- The bomb's own blast still plays; on top of it a flash, a shockwave and a mushroom cloud the camera pulls back for.
function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	FxCamera.Flash()
	FxCamera.Frame(
		FxDraw.At(x, y + radius * CLOUD_HEIGHT * 0.55),
		math.max(PULLBACK_MIN_WIDTH, radius * PULLBACK_WIDTH_PER_RADIUS),
		PULLBACK_SECONDS
	)
	FxDraw.Ring(x, y, radius * 0.3, radius * 2.6, 0.7, FIRE)
	FxDraw.Later(0.12, function()
		FxDraw.Ring(x, y, radius * 0.2, radius * 1.8, 0.6, HOT)
	end)
	mushroom(x, y, radius)
	skirt(x, radius)
	FxDraw.Spray(FxDraw.At(x, y), 30, EMBERS, 48, true, 1.6)
	FxDraw.Later(AFTERSHOCK_DELAY, function()
		FxCamera.Shake(radius * 0.5)
	end)
end

return Kit
