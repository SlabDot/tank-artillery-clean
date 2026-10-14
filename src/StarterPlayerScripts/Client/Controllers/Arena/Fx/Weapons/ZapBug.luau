--!strict

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local FxKitArt = require("../FxKitArt")
local FxSound = require("../FxSound")

local CHAIN_SECONDS = WeaponConfig.Visuals.ChainSeconds
local CYAN = Color3.fromRGB(110, 235, 255)
local BLUE = Color3.fromRGB(70, 140, 255)
local WHITE = Color3.new(1, 1, 1)
local FIZZLE_SMOKE = Color3.fromRGB(120, 120, 130)
local ARC_WIDTH = 1.2
local FLICKERS = 4
local SPARK_SIZE = 4
local HULL_LIFT = 1.5
local CRACKLE_DELAY = 0.12
local BUZZ_SPEED = 38
local BUZZ_WIGGLE = 0.45
local STATIC_EVERY = 0.14
local BUZZ_SOUND_EVERY = 0.35
local STATIC_REACH = 2.2
local STATIC_SECONDS = 0.08
local CAGE_BOLTS = 5
local CAGE_REACH = 6
local CAGE_FLICKERS = 2
local CAGE_GAP = 0.09
-- The spark zips over the gap on a little hump, so the jump reads as a hop from one tank to the next.
local HOP_SECONDS = 0.14
local HOP_ARCH = 0.25
local HOPS = 3
local HOP_STEP = 2.2
local HOP_SECONDS_EACH = 0.16
local HOP_HEIGHT = 1.6
-- A flight ending this close above the ground went into the dirt, not into a tank's hull.
local GROUND_MARGIN = 1

local Kit: FxKitTypes.Kit = {}

function Kit.Quiet(): boolean
	return true
end

local function spark(position: Vector3, size: number)
	local flash = FxBlasts.GlowBall(position, size * 0.4, CYAN, 0.3)
	if flash then
		FxArena.Tween(flash, 0.22, { Size = Vector3.one * size, Transparency = 1 })
	end
	local rng = FxArena.rng
	for _ = 1, 3 do
		local theta = rng:NextNumber(0, math.pi * 2)
		local tip = position + Vector3.new(math.cos(theta), math.sin(theta), 0) * size
		FxDraw.Bolt(position, tip, BLUE, 0.2, 0.3)
	end
	FxDraw.Spray(position, 8, { CYAN, WHITE, BLUE }, 22, true, 0.3)
end

-- The bug buzzes along its arc with little static snaps crackling off it.
local function buzz(): FxKitTypes.Rider
	local last: Vector3? = nil
	local nextStatic = 0
	local nextBuzz = 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if elapsed >= nextBuzz then
				nextBuzz = elapsed + BUZZ_SOUND_EVERY
				FxSound.Cue("ZapBug", "Buzz", position, FxArena.rng:NextNumber(0.9, 1.1))
			end
			local previous = last or position
			last = position
			local heading = position - previous
			if body and heading.Magnitude > 1e-3 then
				local side = Vector3.new(-heading.Unit.Y, heading.Unit.X, 0)
				body:PivotTo(body:GetPivot() + ArenaScale.Vector(side * math.sin(elapsed * BUZZ_SPEED) * BUZZ_WIGGLE))
			end
			if elapsed >= nextStatic and not FxArena.quality.low then
				nextStatic = elapsed + STATIC_EVERY
				local theta = FxArena.rng:NextNumber(0, math.pi * 2)
				local tip = position + Vector3.new(math.cos(theta), math.sin(theta), 0) * STATIC_REACH
				FxDraw.Bolt(position, tip, CYAN, STATIC_SECONDS, 0.15)
			end
		end,
	}
end

-- Missing a tank, the bug sputters along the ground in shrinking hops and fizzles out in a puff.
local function sputter(weaponId: string, position: Vector3, heading: Vector3)
	local dir = if heading.X < 0 then -1 else 1
	local here = position - FxArena.origin
	for hop = 1, HOPS do
		FxDraw.Later((hop - 1) * HOP_SECONDS_EACH, function()
			local x = here.X + dir * HOP_STEP * hop
			local ground = Terrain.HeightAt(FxArena.heights, x)
			local spot = FxDraw.At(x, ground + HOP_HEIGHT / hop)
			FxDraw.Spray(spot, 4, { CYAN, WHITE }, 8 / hop + 4, true, 0.25)
			FxSound.Cue(weaponId, "Fizzle", spot, 1 + (HOPS - hop) * 0.15)
			if hop == HOPS then
				FxKitArt.Puff(spot, 5, FIZZLE_SMOKE, 0.6)
			end
		end)
	end
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local flying = buzz()
	local last = info.samples[#info.samples]
	if last[2] > Terrain.HeightAt(FxArena.heights, last[1]) + GROUND_MARGIN then
		return flying
	end
	local heading = Vector3.zero
	local seen: Vector3? = nil
	return FxKitArt.Combine(flying, {
		Step = function(_elapsed: number, position: Vector3)
			local previous = seen
			if previous and (position - previous).Magnitude > 1e-3 then
				heading = position - previous
			end
			seen = position
		end,
		Finish = function(position: Vector3)
			FxDraw.Spray(position, 6, { CYAN, WHITE }, 8, true, 0.3)
			sputter(info.weaponId, position, heading)
		end,
	})
end

-- Bolts lash down onto the hull from all round it, twice: the tank lights up like a bug zapper.
local function cage(position: Vector3)
	local rng = FxArena.rng
	for flicker = 0, CAGE_FLICKERS - 1 do
		FxDraw.Later(flicker * CAGE_GAP, function()
			for index = 1, CAGE_BOLTS do
				local theta = math.pi * (index - 0.5) / CAGE_BOLTS + rng:NextNumber(-0.2, 0.2)
				local from = position + Vector3.new(math.cos(theta), math.sin(theta), 0) * CAGE_REACH
				FxDraw.Bolt(from, position, CYAN, CAGE_GAP * 1.4, 0.4)
			end
		end)
	end
end

-- The spark hops along a hump from one tank to the other, the arc crackling behind it.
local function arc(weaponId: any, from: Vector3, to: Vector3)
	FxSound.Cue(weaponId, "Chain", from)
	local mid = (from + to) / 2 + Vector3.new(0, (to - from).Magnitude * HOP_ARCH, 0)
	local ball = FxDraw.Neon("ZapHop", Vector3.one * 1.6, WHITE, CFrame.new(from), HOP_SECONDS)
	if ball then
		ball.Shape = Enum.PartType.Ball
		FxArena.Tween(ball, HOP_SECONDS / 2, { Position = mid }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		local half = HOP_SECONDS / 2
		FxArena.Tween(ball, half, { Position = to }, Enum.EasingStyle.Sine, Enum.EasingDirection.In, half)
	end
	FxDraw.Bolt(from, mid, CYAN, HOP_SECONDS, ARC_WIDTH)
	FxDraw.Later(HOP_SECONDS / 2, function()
		FxDraw.Bolt(mid, to, CYAN, HOP_SECONDS, ARC_WIDTH)
	end)
	local each = CHAIN_SECONDS / FLICKERS
	for index = 1, FLICKERS - 1 do
		FxDraw.Later(HOP_SECONDS + (index - 1) * each, function()
			FxDraw.Bolt(from, mid, CYAN, each * 1.2, ARC_WIDTH * 0.7)
			FxDraw.Bolt(mid, to, CYAN, each * 1.2, ARC_WIDTH * 0.7)
		end)
	end
	FxDraw.Later(HOP_SECONDS, function()
		spark(to, SPARK_SIZE * 1.3)
		cage(to)
		FxSound.Cue(weaponId, "Crackle", to)
	end)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = data.fx
	if type(fx) ~= "table" then
		return
	end
	local hit = fx.zap
	if type(hit) == "table" then
		local x, y = FxDraw.Number(hit[1]), FxDraw.Number(hit[2])
		if x and y then
			local position = FxDraw.At(x, y)
			spark(position, SPARK_SIZE)
			cage(position)
			FxDraw.Later(CRACKLE_DELAY, function()
				FxSound.Cue(data.weaponId, "Crackle", position)
			end)
		end
	end
	local chain = fx.chain
	if type(chain) == "table" then
		local x1, y1 = FxDraw.Number(chain[1]), FxDraw.Number(chain[2])
		local x2, y2 = FxDraw.Number(chain[3]), FxDraw.Number(chain[4])
		if x1 and y1 and x2 and y2 then
			arc(data.weaponId, FxDraw.At(x1, y1 + HULL_LIFT), FxDraw.At(x2, y2 + HULL_LIFT))
		end
	end
end

return Kit
