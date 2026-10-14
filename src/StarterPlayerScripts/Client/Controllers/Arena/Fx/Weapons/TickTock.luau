--!strict
local RunService = game:GetService("RunService")

local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local AMBER = Color3.fromRGB(255, 176, 40)
local FACE = Color3.fromRGB(255, 244, 214)
local HAND = Color3.fromRGB(50, 40, 30)
local PULSE_START = 3
local PULSE_END = 14
local GLOW_SIZE = 2.4
local GLOW_Z = 1.2
-- Rolling body radius for each stud of the weapon's shell size.
local ROLL_RADIUS = 1.1
local FLASH_SECONDS = 0.4
local GLOW_FLASH_SECONDS = 0.25
local CLOCKS = 6
local CLOCK_SIZE = 1.3
local CLOCK_SPEED = 14
local CLOCK_SECONDS = 0.6
local FACE_TURN = CFrame.Angles(0, math.pi / 2, 0)
local HAND_LIFT = Vector3.new(0, 0, 0.25)
local TICK_SLOW = 0.45
local TICK_FAST = 0.16
local TICK_PITCH_RISE = 0.35
local HOP_SQUASH_SECONDS = 0.3
local HOP_SQUASH = 0.3
local RATTLE_FROM = 0.6
local RATTLE_SHAKE = 0.35
local RATTLE_TILT = 0.3
local RATTLE_SPEED = 55
local RING_DASH = Vector3.new(0.9, 0.18, 0.18)
local RING_SECONDS = 0.16
local FACE_FLY_SECONDS = 0.75
local FACE_REST = 0.5
local FACE_SPIN = 9
local HANDS_SPIN = 30

local Kit: FxKitTypes.Kit = {}

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return if info.kind == "Roll" then { spin = 0 } else nil
end

-- The hop off the first landing: the first sample where the path stops falling and starts rising.
local function hopTime(samples: { { number } }): number?
	for index = 2, #samples - 1 do
		local y = samples[index][2]
		if y <= samples[index - 1][2] and y < samples[index + 1][2] then
			return (index - 1) * Ballistics.SampleSeconds
		end
	end
	return nil
end

local function hopRider(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local hop = hopTime(info.samples)
	if not hop then
		return nil
	end
	local landed = false
	local scale: number? = nil
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if not landed and elapsed >= hop then
				landed = true
				FxSound.Cue(info.weaponId, "Land", position)
			end
			local since = elapsed - hop
			if body and since >= 0 and since <= HOP_SQUASH_SECONDS then
				scale = scale or body:GetScale()
				local t = since / HOP_SQUASH_SECONDS
				body:ScaleTo((scale :: number) * (1 - HOP_SQUASH * math.sin(t * math.pi * 2) * (1 - t)))
			end
		end,
	}
end

-- Little "ring ring" dashes either side of the clock as the alarm goes off.
local function ringDashes(position: Vector3, reach: number)
	for _, side in { -1, 1 } do
		for _, lift in { -0.5, 0.5 } do
			local spot = position + Vector3.new(side * reach, lift * reach * 0.8, GLOW_Z)
			local cframe = CFrame.new(spot) * CFrame.Angles(0, 0, side * lift * 1.1)
			local dash = FxKitArt.Piece("Ring", RING_DASH, HAND, cframe, RING_SECONDS)
			if dash then
				FxArena.Tween(dash, RING_SECONDS, { Transparency = 1, CFrame = cframe + Vector3.new(side * 0.6, 0, 0) })
			end
		end
	end
end

-- Rolls by the distance covered while its face glows amber, pulsing and ticking faster as the fuse runs down;
-- near the end the alarm goes off and the whole clock rattles.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Shell" then
		return hopRider(info)
	end
	local folder = FxDraw.Folder()
	if info.kind ~= "Roll" or not folder then
		return nil
	end
	local radius = info.style.size * ROLL_RADIUS
	local start = FxArena.SamplePosition(info.samples, 1)
	local glow = SceneryParts.Ball("TickGlow", GLOW_SIZE, AMBER, start, folder, { material = Enum.Material.SmoothPlastic })
	local lastX: number? = nil
	local turned, phase, lastElapsed, nextTick = 0, 0, 0, 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			turned += position.X - (lastX or position.X)
			lastX = position.X
			local progress = math.clamp(elapsed / math.max(info.flight, 1e-3), 0, 1)
			phase += (elapsed - lastElapsed) * (PULSE_START + (PULSE_END - PULSE_START) * progress) * math.pi * 2
			lastElapsed = elapsed
			local alarm = math.max(0, (progress - RATTLE_FROM) / (1 - RATTLE_FROM))
			if elapsed >= nextTick then
				nextTick = elapsed + TICK_SLOW + (TICK_FAST - TICK_SLOW) * progress
				FxSound.Cue(info.weaponId, "Tick", position, 1 + TICK_PITCH_RISE * progress)
				if alarm > 0 then
					FxSound.Cue(info.weaponId, "Ring", position, 1 + 0.1 * alarm)
					ringDashes(position, radius * 1.8)
				end
			end
			if body then
				local rng = FxArena.rng
				local shake = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(0, 1), 0) * RATTLE_SHAKE * alarm
				local tilt = math.sin(elapsed * RATTLE_SPEED) * RATTLE_TILT * alarm
				local turn = CFrame.Angles(0, 0, -turned / radius + tilt)
				body:PivotTo(CFrame.new(ArenaScale.Out(position + shake)) * turn)
			end
			glow.CFrame = CFrame.new(ArenaScale.Out(position + Vector3.new(0, 0, GLOW_Z)))
			glow.Transparency = 0.25 + 0.7 * (0.5 + 0.5 * math.cos(phase))
		end,
		Finish = function()
			glow:Destroy()
		end,
	}
end

local function animate(seconds: number, step: (t: number) -> boolean)
	local start = os.clock()
	local real = math.max(FxArena.Real(seconds), 1e-3)
	local connection: RBXScriptConnection? = nil
	connection = RunService.Heartbeat:Connect(function()
		local t = math.min((os.clock() - start) / real, 1)
		if not step(t) or t >= 1 then
			(connection :: RBXScriptConnection):Disconnect()
		end
	end)
end

local function clockFace(name: string, diameter: number, cframe: CFrame, seconds: number): Part?
	local size = Vector3.new(0.25, diameter, diameter)
	return FxKitArt.Piece(name, size, FACE, cframe * FACE_TURN, seconds, { shape = Enum.PartType.Cylinder })
end

local function clockSpark(center: Vector3, theta: number)
	local direction = Vector3.new(math.cos(theta), math.sin(theta), 0)
	local face = clockFace("ClockSpark", CLOCK_SIZE, CFrame.new(center), CLOCK_SECONDS)
	local handSize = Vector3.new(0.15, CLOCK_SIZE * 0.45, 0.15)
	local hand = FxKitArt.Piece("ClockHand", handSize, HAND, CFrame.new(center + HAND_LIFT), CLOCK_SECONDS)
	local travel = direction * CLOCK_SPEED * CLOCK_SECONDS
	for _, part in { face, hand } do
		if part then
			FxArena.Tween(part, CLOCK_SECONDS, { CFrame = ArenaScale.InFrame(part.CFrame) + travel, Transparency = 1 })
		end
	end
end

-- The after-beat: the clock's face pops off, hands whirling, flips through the air and lands beside the crater.
local function faceFliesOff(center: Vector3, radius: number)
	local diameter = math.max(radius * 0.3, 2)
	local seconds = FxArena.Real(FACE_FLY_SECONDS) + FACE_REST + 0.4
	local face = clockFace("FlyingFace", diameter, CFrame.new(center), seconds)
	local handSize = Vector3.new(0.18, diameter * 0.42, 0.18)
	local long = FxKitArt.Piece("Hand", handSize, HAND, CFrame.new(center), seconds)
	local short = FxKitArt.Piece("Hand", handSize * Vector3.new(1, 0.65, 1), HAND, CFrame.new(center), seconds)
	if not face or not long or not short then
		return
	end
	local side = if FxArena.rng:NextNumber() < 0.5 then -1 else 1
	local toX = center.X + side * radius * 0.9
	FxSound.Cue("TickTock", "Sproing", center)
	local landY = FxArena.origin.Y + Terrain.HeightAt(FxArena.heights, toX - FxArena.origin.X) + diameter / 2
	local front = Vector3.new(0, 0, 0.2)
	animate(FACE_FLY_SECONDS, function(t: number): boolean
		if not face.Parent then
			return false
		end
		local x = center.X + (toX - center.X) * t
		local y = center.Y + (landY - center.Y) * t + radius * 0.9 * 4 * t * (1 - t)
		local at = CFrame.new(x, y, center.Z) * CFrame.Angles(0, 0, -side * FACE_SPIN * t * (1 - t * 0.6))
		face.CFrame = ArenaScale.OutFrame(at * FACE_TURN)
		for index, hand in { long, short } do
			local turn = HANDS_SPIN * t * (if index == 1 then 1 else 0.3)
			local arm = at * CFrame.Angles(0, 0, -turn)
			hand.CFrame = ArenaScale.OutFrame(arm * CFrame.new(0, ArenaScale.Unstuds(hand.Size.Y) / 2, 0) + front)
		end
		return true
	end)
	for _, part in { face, long, short } do
		FxArena.Tween(part, 0.4, { Transparency = 1 }, nil, nil, FxArena.Real(FACE_FLY_SECONDS) + FACE_REST)
	end
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	FxDraw.Ring(x, y, 1, radius, FLASH_SECONDS, AMBER)
	local center = FxDraw.At(x, y)
	local flash = FxBlasts.GlowBall(center, radius * 0.6, AMBER, GLOW_FLASH_SECONDS + 0.05)
	if flash then
		FxArena.Tween(flash, GLOW_FLASH_SECONDS, { Size = Vector3.one * radius * 1.6, Transparency = 1 })
	end
	local count = FxArena.Count(CLOCKS)
	for index = 1, count do
		clockSpark(center, math.pi * 2 * index / count)
	end
	faceFliesOff(center + Vector3.new(0, radius * 0.2, 0), radius)
end

return Kit
