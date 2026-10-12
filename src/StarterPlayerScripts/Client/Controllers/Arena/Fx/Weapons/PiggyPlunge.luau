--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBits = require(script.Parent.Parent:WaitForChild("FxBits"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local FxTunnels = require(script.Parent.Parent:WaitForChild("FxTunnels"))

local PINK = Color3.fromRGB(255, 140, 190)
local PINK_LIGHT = Color3.fromRGB(255, 210, 230)
local GOLD = Color3.fromRGB(255, 200, 60)
local DIRT = { Color3.fromRGB(122, 90, 60), Color3.fromRGB(96, 70, 46), Color3.fromRGB(150, 116, 80) }
-- The model's snout points at the camera; a quarter turn about Y points it along +X (or -X going left).
local SNOUT_RIGHT = CFrame.Angles(0, math.pi / 2, 0)
local SNOUT_LEFT = CFrame.Angles(0, -math.pi / 2, 0)
local SPARKLE_EVERY = 0.07
local SPARKLE_COUNT = 2
local SPARKLE_SPEED = 6
local SPARKLE_LIFE = 0.5
local CHIP_EVERY = 0.06
local CHIP_COUNT = 3
local CHIP_SPEED = 16
local CHIP_LIFE = 0.5
local CHIP_SPREAD = 0.6
local CHIP_GRAVITY = 40
local TUNNEL_RADIUS = WeaponConfig.Weapons.PiggyPlunge.tune.boreRadius
local BLAST_PINK = 14
local BLAST_GOLD = 10
local BLAST_SPEED = 30
local BLAST_LIFE = 0.8
local FLASH_SECONDS = 0.3
local DRILL_EVERY = 0.45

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

-- Nose-first along its path: pink sparkles in the air. Underground it drills a tunnel and rides in front of it, so it
-- is seen inside the ground's cross-section, throwing dirt chips behind it.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local drilling = info.kind == "Bore"
	local every = if drilling then CHIP_EVERY else SPARKLE_EVERY
	local first = info.samples[1]
	local dig = if drilling then FxTunnels.Start(first[1], first[2], TUNNEL_RADIUS) else nil
	local last: Vector3? = nil
	local heading, facingLeft = 0, false
	local nextPuff = 0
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
			if dig then
				local at = position - FxArena.origin
				FxTunnels.Grow(dig, at.X, at.Y)
				if body and not front then
					front = FxTunnels.BodyZ(body)
				end
				shown = position + Vector3.new(0, 0, front or 0)
				if not nextDrill then
					nextDrill = elapsed + DRILL_EVERY
					FxSound.Cue(info.weaponId, "Dive", position)
					FxSound.Cue(info.weaponId, "Drill", position)
				elseif elapsed >= nextDrill then
					nextDrill = elapsed + DRILL_EVERY
					FxSound.Cue(info.weaponId, "Drill", position)
				end
			end
			if body then
				local snout = if facingLeft then SNOUT_LEFT else SNOUT_RIGHT
				body:PivotTo(CFrame.new(shown) * CFrame.Angles(0, 0, heading) * snout)
			end
			if elapsed < nextPuff then
				return
			end
			nextPuff = elapsed + every
			if dig then
				throwChips(shown, delta)
			else
				FxDraw.Spray(position, SPARKLE_COUNT, { PINK, PINK_LIGHT }, SPARKLE_SPEED, true, SPARKLE_LIFE)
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

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	FxDraw.Spray(center, BLAST_PINK, { PINK, PINK_LIGHT }, BLAST_SPEED, true, BLAST_LIFE)
	FxDraw.Spray(center, BLAST_GOLD, { GOLD }, BLAST_SPEED, true, BLAST_LIFE)
	local flash = FxBlasts.GlowBall(center, radius * 0.4, PINK_LIGHT, FLASH_SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius * 1.1, Transparency = 1 })
	end
end

return Kit
