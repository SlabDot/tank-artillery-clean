--!strict
local FxArena = require(script.Parent.Parent.FxArena)
local FxCamera = require(script.Parent.Parent.FxCamera)
local FxDraw = require(script.Parent.Parent.FxDraw)
local FxKitArt = require(script.Parent.Parent.FxKitArt)
local FxKitTypes = require(script.Parent.Parent.FxKitTypes)
local FxSound = require(script.Parent.Parent.FxSound)

local WEAPON_ID = "BunkerBuster"
local HOT = Color3.fromRGB(255, 220, 140)
local ORANGE = Color3.fromRGB(255, 120, 30)
local DIRT = { Color3.fromRGB(122, 84, 52), Color3.fromRGB(150, 110, 70), Color3.fromRGB(96, 66, 42) }
local ROCKS = { Color3.fromRGB(70, 70, 76), Color3.fromRGB(96, 92, 90), Color3.fromRGB(122, 84, 52) }
local SPARKS = { HOT, ORANGE }
local DUST = Color3.fromRGB(150, 118, 84)
local DRILL_SPIN = 18
local GRIND_SPIN = 40
local FLAME_EVERY = 0.03
local FLAME_SIZE = 1.4
local FLAME_SECONDS = 0.25
local GRIND_EVERY = 0.05
local GRIND_JITTER = 0.15
local GRIND_SHAKE = 0.6
-- The hold model would otherwise draw at the resting kind's bigger scale.
local HOLD_SCALE = 0.75
local ZOOM_LEAD = 0.5
local ZOOM_WIDTH = 70
local ZOOM_HOLD = 1
local COLUMN_PUFFS = 6
local RELEASE_WIDTH = 120
local RELEASE_SECONDS = 1.1

local Kit: FxKitTypes.Kit = {}

-- The direction each shooter's drill last flew, so the charge waiting in the hole keeps pointing the same way.
local headings: { [number]: number } = {}

local function flame(position: Vector3)
	local piece = FxKitArt.Piece("BusterFlame", Vector3.one * FLAME_SIZE, ORANGE, CFrame.new(position), FLAME_SECONDS, {
		material = Enum.Material.Neon,
		shape = Enum.PartType.Ball,
	})
	if piece then
		FxArena.Tween(piece, FLAME_SECONDS, { Size = Vector3.one * FLAME_SIZE * 2, Transparency = 1 })
	end
end

local function spin(body: Model, turn: number)
	body:PivotTo(body:GetPivot() * CFrame.Angles(turn, 0, 0))
end

local function flying(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local last = info.samples[#info.samples]
	local landing = FxArena.World(last[1], last[2], 0)
	local previous: Vector3? = nil
	local nextFlame = 0
	local zoomed = info.variant == 2
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if previous and (position - previous).Magnitude > 1e-3 then
				local heading = position - previous
				headings[info.userId] = math.atan2(heading.Y, heading.X)
			end
			previous = position
			if body then
				spin(body, elapsed * DRILL_SPIN)
			end
			if elapsed >= nextFlame then
				nextFlame = elapsed + FLAME_EVERY
				flame(position)
			end
			if not zoomed and info.flight - elapsed <= ZOOM_LEAD then
				zoomed = true
				FxCamera.Frame(landing, ZOOM_WIDTH, info.flight - elapsed + ZOOM_HOLD)
			end
		end,
	}
end

-- The second charge sits in the hole it opened, grinding: dirt and sparks fly and the ground shakes.
local function grinding(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local nextGrind = 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if body then
				local rng = FxArena.rng
				local jitter = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), 0) * GRIND_JITTER
				local angle = headings[info.userId] or -math.pi / 2
				local facing = CFrame.new(position + jitter) * CFrame.Angles(0, 0, angle)
				body:PivotTo(facing * CFrame.Angles(elapsed * GRIND_SPIN, 0, 0))
			end
			if elapsed >= nextGrind then
				nextGrind = elapsed + GRIND_EVERY
				FxDraw.Spray(position, 3, DIRT, 26, false, 0.8)
				FxDraw.Spray(position, 2, SPARKS, 30, true, 0.35)
				FxCamera.Shake(GRIND_SHAKE)
			end
		end,
	}
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return if info.resting then { spin = 0, scale = HOLD_SCALE, trail = false } else { trailColor = ORANGE }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Shell" then
		return nil
	end
	if info.resting then
		local first = info.samples[1]
		FxSound.Cue(WEAPON_ID, "Drill", FxDraw.At(first[1], first[2]))
		return grinding(info)
	end
	return flying(info)
end

local function breakIn(x: number, y: number, radius: number)
	local center = FxDraw.At(x, y)
	FxDraw.Spray(center, 14, DIRT, 34, false, 1.2)
	FxKitArt.Smoke(center, 6, DUST, radius / 8)
	FxSound.Cue(WEAPON_ID, "Rumble", center)
end

-- Underground blast: a flash, a column of fire up out of the hole and rocks flung high.
local function eruption(x: number, y: number, radius: number)
	local center = FxDraw.At(x, y)
	FxSound.Cue(WEAPON_ID, "Erupt", center)
	FxCamera.Flash()
	FxCamera.Frame(center + Vector3.new(0, radius, 0), RELEASE_WIDTH, RELEASE_SECONDS)
	for index = 1, COLUMN_PUFFS do
		local share = index / COLUMN_PUFFS
		FxDraw.Later(index * 0.03, function()
			local to = center + Vector3.new(0, radius * 2.2 * share, 0)
			FxKitArt.Billow(center, to, Vector2.new(radius * 0.25, radius * 0.5), HOT, ORANGE, 1.1)
		end)
	end
	FxDraw.Spray(center, 26, ROCKS, 58, false, 1.8)
	FxDraw.Spray(center, 18, SPARKS, 44, true, 1)
	FxDraw.Ring(x, y, radius * 0.3, radius * 1.8, 0.5, ORANGE)
	FxKitArt.Smoke(center, 10, DUST, radius / 6)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local fx = data.fx
	local charge = if type(fx) == "table" then fx.charge else nil
	if charge == 2 then
		eruption(x, y, radius)
	else
		breakIn(x, y, radius)
	end
end

return Kit
