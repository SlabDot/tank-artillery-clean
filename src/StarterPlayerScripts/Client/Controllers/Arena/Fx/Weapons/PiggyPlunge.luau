--!strict

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local FxTunnels = require("../FxTunnels")

local PINK = Color3.fromRGB(255, 140, 190)
local PINK_LIGHT = Color3.fromRGB(255, 210, 230)
local GOLD = Color3.fromRGB(255, 200, 60)
local GOLD_DARK = Color3.fromRGB(220, 160, 40)
local DIRT = { Color3.fromRGB(122, 90, 60), Color3.fromRGB(96, 70, 46), Color3.fromRGB(150, 116, 80) }
local DUST = Color3.fromRGB(150, 116, 80)
-- The model's snout points at the camera; a quarter turn about Y points it along +X (or -X going left).
local SNOUT_RIGHT = CFrame.Angles(0, math.pi / 2, 0)
local SNOUT_LEFT = CFrame.Angles(0, -math.pi / 2, 0)
local SPARKLE_EVERY = 0.07
local SPARKLE_COUNT = 2
local SPARKLE_SPEED = 6
local SPARKLE_LIFE = 0.5
local WAGGLE_SPEED = 14
local WAGGLE_ANGLE = 0.22
local CHIP_EVERY = 0.06
local CHIP_COUNT = 3
local CHIP_SPEED = 16
local CHIP_LIFE = 0.5
local CHIP_SPREAD = 0.6
local CHIP_GRAVITY = 40
local DIG_JITTER = 0.2
-- While it digs, little dirt fountains pop out of the surface right above it, so you can follow it underground.
local MOLE_EVERY = 0.2
local MOLE_COUNT = 3
local MOLE_SPEED = 14
local SPLASH_COUNT = 14
local SPLASH_SPEED = 26
local TUNNEL_RADIUS = WeaponConfig.Weapons.PiggyPlunge.tune.boreRadius
local DRILL_EVERY = 0.45
local SNORT_PITCH = 1.7
local SHARDS = 12
local COINS = 12
local COIN_SIZE = Vector3.new(0.9, 0.9, 0.25)
local COIN_SPEED = 34
local COIN_LIFE = 1.8
local COIN_GRAVITY = 70
local BLAST_SPEED = 30
local BLAST_LIFE = 0.8
local FLASH_SECONDS = 0.25

local Kit: FxKitTypes.Kit = {}

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return { spin = 0, trailColor = PINK, emitters = if info.kind == "Bore" then false else nil }
end

-- Thrown back up the tunnel behind the snout, in front of the tunnel so they read against it.
local function throwChips(position: Vector3, travel: Vector3)
	local back = if travel.Magnitude > 1e-3 then -travel.Unit else Vector3.yAxis
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(CHIP_COUNT) do
		local spread = Vector3.new(rng:NextNumber(-CHIP_SPREAD, CHIP_SPREAD), rng:NextNumber(-CHIP_SPREAD, CHIP_SPREAD), 0)
		FxBits.Spawn({
			position = position,
			velocity = (back + spread).Unit * CHIP_SPEED * rng:NextNumber(0.5, 1),
			size = Vector3.one * rng:NextNumber(0.3, 0.6),
			color = FxArena.Pick(DIRT),
			life = CHIP_LIFE * rng:NextNumber(0.8, 1.2),
			gravity = CHIP_GRAVITY,
			neon = false,
			grounded = false,
		})
	end
end

local function moleHill(position: Vector3)
	local at = position - FxArena.origin
	local surface = Terrain.HeightAt(FxArena.heights, at.X)
	if surface - at.Y < TUNNEL_RADIUS then
		return
	end
	local top = FxDraw.At(at.X, surface)
	FxDraw.Spray(top, MOLE_COUNT, DIRT, MOLE_SPEED, false, 0.7)
	FxKitArt.Puff(top, 1, DUST, 0.4)
end

-- Where the snout meets the ground: a splash of dirt and a snort as it dives in.
local function dive(weaponId: string, position: Vector3)
	FxSound.Cue(weaponId, "Dive", position)
	FxSound.Cue(weaponId, "Drill", position)
	FxDraw.Spray(position, SPLASH_COUNT, DIRT, SPLASH_SPEED, false, 1)
	FxKitArt.Puff(position, 4, DUST, 0.8)
end

-- Nose-first along its path, waggling, pink sparkles in the air. Underground it drills a tunnel and rides in front of
-- it, so it is seen inside the ground's cross-section, jittering as it digs and throwing dirt chips behind it.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local drilling = info.kind == "Bore"
	local every = if drilling then CHIP_EVERY else SPARKLE_EVERY
	local first = info.samples[1]
	local dig = if drilling then FxTunnels.Start(first[1], first[2], TUNNEL_RADIUS) else nil
	local last: Vector3? = nil
	local heading, facingLeft = 0, false
	local nextPuff, nextMole = 0, 0
	local front: number? = nil
	local nextDrill: number? = nil
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			local delta = position - (last or position)
			last = position
			if delta.Magnitude > 1e-3 then
				facingLeft = delta.X < 0
				heading = math.atan2(delta.Y, delta.X) - (if facingLeft then math.pi else 0)
			end
			local shown = position
			local waggle = 0
			if dig then
				local at = position - FxArena.origin
				FxTunnels.Grow(dig, at.X, at.Y)
				if body and not front then
					front = FxTunnels.BodyZ(body)
				end
				local rng = FxArena.rng
				local jitter = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), 0) * DIG_JITTER
				shown = position + Vector3.new(0, 0, front or 0) + jitter
				if not nextDrill then
					nextDrill = elapsed + DRILL_EVERY
					dive(info.weaponId, position)
				elseif elapsed >= nextDrill then
					nextDrill = elapsed + DRILL_EVERY
					FxSound.Cue(info.weaponId, "Drill", position)
				end
				if elapsed >= nextMole then
					nextMole = elapsed + MOLE_EVERY
					moleHill(position)
				end
			else
				waggle = math.sin(elapsed * WAGGLE_SPEED) * WAGGLE_ANGLE
			end
			if body then
				local snout = if facingLeft then SNOUT_LEFT else SNOUT_RIGHT
				body:PivotTo(ArenaScale.OutFrame(CFrame.new(shown) * CFrame.Angles(0, 0, heading + waggle) * snout))
			end
			if elapsed < nextPuff then
				return
			end
			nextPuff = elapsed + every
			if dig then
				throwChips(shown, delta)
			else
				FxDraw.Spray(position, SPARKLE_COUNT, { PINK, PINK_LIGHT }, SPARKLE_SPEED, false, SPARKLE_LIFE)
			end
		end,
		Finish = function(position: Vector3)
			if dig then
				local at = position - FxArena.origin
				FxTunnels.Grow(dig, at.X, at.Y)
			end
		end,
	}
end

-- The piggy bank bursts: pink shards and a fountain of gold coins that rain back down and settle.
local function coins(center: Vector3)
	FxSound.Cue("PiggyPlunge", "Coins", center)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(COINS) do
		local theta = math.rad(rng:NextNumber(55, 125))
		FxBits.Spawn({
			position = center,
			velocity = Vector3.new(math.cos(theta), math.sin(theta), rng:NextNumber(-0.15, 0.15))
				* COIN_SPEED
				* rng:NextNumber(0.6, 1),
			size = COIN_SIZE,
			color = if rng:NextNumber() < 0.3 then GOLD_DARK else GOLD,
			life = COIN_LIFE * rng:NextNumber(0.85, 1.15),
			gravity = COIN_GRAVITY,
			neon = false,
			grounded = true,
		})
	end
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	FxSound.Cue(data.weaponId, "Dive", center, SNORT_PITCH)
	FxDraw.Spray(center, SHARDS, { PINK, PINK_LIGHT }, BLAST_SPEED, false, BLAST_LIFE)
	coins(center)
	FxKitArt.Stars(center, 5, { GOLD, PINK_LIGHT }, 1, radius * 0.8, FLASH_SECONDS)
	local flash = FxBlasts.GlowBall(center, radius * 0.4, PINK_LIGHT, FLASH_SECONDS + 0.05)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius * 1.1, Transparency = 1 })
	end
end

return Kit
