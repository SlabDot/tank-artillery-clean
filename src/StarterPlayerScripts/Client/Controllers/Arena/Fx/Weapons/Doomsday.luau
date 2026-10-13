--!strict
local FxArena = require("../FxArena")
local FxCamera = require("../FxCamera")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")

local WEAPON_ID = "Doomsday"
local HOT = Color3.fromRGB(255, 236, 170)
local FIRE = Color3.fromRGB(255, 140, 40)
local GLOW = Color3.fromRGB(255, 96, 24)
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
local CLOUD_HEIGHT = 1.7
local PULLBACK_WIDTH_PER_RADIUS = 9
local PULLBACK_MIN_WIDTH = 150
local PULLBACK_SECONDS = 2.4
local AFTERSHOCK_DELAY = 0.4
local SHOCKWAVE_REACH = 1.9
local INNER_REACH = 1.3
local EMBER_COUNT = 22
local EMBER_SPEED = 34
local RUMBLE_DELAY = 0.35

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
		material = Enum.Material.SmoothPlastic,
		transparency = 0.25,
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

-- The bomb's own authored impact (Assets/ImpactFx/Doomsday) plays the cloud; on top of it a flash and a shockwave
-- the camera pulls back for.
function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	FxSound.Cue(WEAPON_ID, "Boom", center)
	FxDraw.Later(0.05, function()
		FxSound.Cue(WEAPON_ID, "Body", center)
	end)
	FxDraw.Later(RUMBLE_DELAY, function()
		FxSound.Cue(WEAPON_ID, "Rumble", center)
	end)
	FxDraw.Later(AFTERSHOCK_DELAY + 0.1, function()
		FxSound.Cue(WEAPON_ID, "Aftershock", center)
	end)
	FxCamera.Flash()
	FxCamera.Frame(
		FxDraw.At(x, y + radius * CLOUD_HEIGHT * 0.55),
		math.max(PULLBACK_MIN_WIDTH, radius * PULLBACK_WIDTH_PER_RADIUS),
		PULLBACK_SECONDS
	)
	FxDraw.Ring(x, y, radius * 0.3, radius * SHOCKWAVE_REACH, 0.7, FIRE)
	FxDraw.Later(0.12, function()
		FxDraw.Ring(x, y, radius * 0.2, radius * INNER_REACH, 0.6, HOT)
	end)
	FxDraw.Spray(FxDraw.At(x, y), EMBER_COUNT, EMBERS, EMBER_SPEED, true, 1.6)
	FxDraw.Later(AFTERSHOCK_DELAY, function()
		FxCamera.Shake(radius * 0.5)
	end)
end

return Kit
