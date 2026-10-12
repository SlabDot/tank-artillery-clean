--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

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
local CLOCKS = 6
local CLOCK_SIZE = 1.3
local CLOCK_SPEED = 14
local CLOCK_SECONDS = 0.6
local FACE_TURN = CFrame.Angles(0, math.pi / 2, 0)
local HAND_LIFT = Vector3.new(0, 0, 0.25)
local TICK_SLOW = 0.45
local TICK_FAST = 0.16
local TICK_PITCH_RISE = 0.35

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
	return {
		Step = function(elapsed: number, position: Vector3)
			if not landed and elapsed >= hop then
				landed = true
				FxSound.Cue(info.weaponId, "Land", position)
			end
		end,
	}
end

-- Rolls by the distance covered while its face glows amber, pulsing and ticking faster as the fuse runs down.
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
	local glow = SceneryParts.Ball("TickGlow", GLOW_SIZE, AMBER, start, folder, { material = Enum.Material.Neon })
	local lastX: number? = nil
	local turned, phase, lastElapsed, nextTick = 0, 0, 0, 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			turned += position.X - (lastX or position.X)
			lastX = position.X
			local progress = math.clamp(elapsed / math.max(info.flight, 1e-3), 0, 1)
			phase += (elapsed - lastElapsed) * (PULSE_START + (PULSE_END - PULSE_START) * progress) * math.pi * 2
			lastElapsed = elapsed
			if elapsed >= nextTick then
				nextTick = elapsed + TICK_SLOW + (TICK_FAST - TICK_SLOW) * progress
				FxSound.Cue(info.weaponId, "Tick", position, 1 + TICK_PITCH_RISE * progress)
			end
			if body then
				body:PivotTo(CFrame.new(position) * CFrame.Angles(0, 0, -turned / radius))
			end
			glow.CFrame = CFrame.new(position + Vector3.new(0, 0, GLOW_Z))
			glow.Transparency = 0.25 + 0.7 * (0.5 + 0.5 * math.cos(phase))
		end,
		Finish = function()
			glow:Destroy()
		end,
	}
end

local function clockSpark(center: Vector3, theta: number)
	local direction = Vector3.new(math.cos(theta), math.sin(theta), 0)
	local size = Vector3.new(0.25, CLOCK_SIZE, CLOCK_SIZE)
	local face = FxDraw.Neon("ClockSpark", size, FACE, CFrame.new(center) * FACE_TURN, CLOCK_SECONDS)
	if face then
		face.Shape = Enum.PartType.Cylinder
	end
	local handSize = Vector3.new(0.15, CLOCK_SIZE * 0.45, 0.15)
	local hand = FxDraw.Neon("ClockHand", handSize, HAND, CFrame.new(center + HAND_LIFT), CLOCK_SECONDS)
	local travel = direction * CLOCK_SPEED * CLOCK_SECONDS
	for _, part in { face, hand } do
		if part then
			FxArena.Tween(part, CLOCK_SECONDS, { CFrame = part.CFrame + travel, Transparency = 1 })
		end
	end
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	FxDraw.Ring(x, y, 1, radius, FLASH_SECONDS, AMBER)
	local center = FxDraw.At(x, y)
	local flash = FxBlasts.GlowBall(center, radius * 0.6, AMBER, FLASH_SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius * 1.6, Transparency = 1 })
	end
	local count = FxArena.Count(CLOCKS)
	for index = 1, count do
		clockSpark(center, math.pi * 2 * index / count)
	end
end

return Kit
