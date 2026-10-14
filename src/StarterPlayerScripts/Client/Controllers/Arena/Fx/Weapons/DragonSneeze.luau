--!strict
local RunService = game:GetService("RunService")

local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxDraw = require("../FxDraw")
local FxFlame = require("../FxFlame")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")

local WEAPON_ID = "DragonSneeze"
local SNOT = Color3.fromRGB(150, 228, 110)
-- The sneeze is fire now: it throws embers, and only the after-beat bubble is snot.
local SPITTLE = { Color3.fromRGB(255, 196, 80), Color3.fromRGB(255, 120, 40), Color3.fromRGB(200, 60, 30) }
-- A big dragon head (WeaponModels/DragonSneeze) rears up at the barrel for the wind-up and lunges on the CHOO.
local HEAD_MODEL = "DragonSneeze"
local HEAD_STUDS = 13
local HEAD_AHEAD = 4
local HEAD_REAR = math.rad(18)
local HEAD_LUNGE = 3
local HEAD_HOLD = 0.7
local HEAD_FADE = 0.3
local SECOND_AH = 0.5
local SECOND_AH_PITCH = 1.25
local SPITTLE_COUNT = 8
local SPITTLE_SPEED = 30
local SPITTLE_SPREAD = 0.35
local BUBBLE_DELAY = 0.35
local BUBBLE_GROW = 0.7
local BUBBLE_HOLD = 0.25
local BUBBLE_SIZE = 2.2
local BUBBLE_WOBBLE = 0.12
local BUBBLE_WOBBLE_SPEED = 18
local POP_PITCH = 1.9
local POP_DROPS = 5

local Kit: FxKitTypes.Kit = {}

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

local function droplets(position: Vector3, direction: Vector3, count: number, speed: number)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(count) do
		local turn = rng:NextNumber(-SPITTLE_SPREAD, SPITTLE_SPREAD)
		local aim = CFrame.Angles(0, 0, turn):VectorToWorldSpace(direction)
		FxBits.Spawn({
			position = position,
			velocity = aim * speed * rng:NextNumber(0.5, 1),
			size = Vector3.one * rng:NextNumber(0.3, 0.6),
			color = FxArena.Pick(SPITTLE),
			life = rng:NextNumber(0.6, 0.9),
			gravity = 40,
			neon = false,
			grounded = true,
		})
	end
end

-- The after-beat: a snot bubble swells out of the barrel, wobbles, and pops with a wet little splat.
local function snotBubble(userId: number, fallback: Vector3)
	local muzzle = FxArena.muzzles[userId]
	local function tip(): Vector3
		local at = if muzzle then muzzle() else nil
		return (at or fallback) + Vector3.new(0, 0, FxDraw.FrontZ)
	end
	local seconds = FxArena.Real(BUBBLE_GROW + BUBBLE_HOLD)
	local bubble = FxKitArt.Piece("SnotBubble", Vector3.one * 0.2, SNOT, CFrame.new(tip()), seconds, {
		material = Enum.Material.Glass,
		transparency = 0.3,
		shape = Enum.PartType.Ball,
	})
	if not bubble then
		return
	end
	local total = BUBBLE_GROW + BUBBLE_HOLD
	animate(total, function(t: number): boolean
		if not bubble.Parent then
			return false
		end
		local grown = math.min(1, t * total / BUBBLE_GROW)
		local wobble = 1 + math.sin(t * total * BUBBLE_WOBBLE_SPEED) * BUBBLE_WOBBLE
		local diameter = BUBBLE_SIZE * grown * grown * wobble
		local at = tip() + Vector3.new(0, diameter * 0.35, 0)
		bubble.Size = ArenaScale.Vector(Vector3.one * math.max(diameter, 0.2))
		bubble.CFrame = CFrame.new(ArenaScale.Out(at))
		if t >= 1 then
			bubble:Destroy()
			droplets(at, Vector3.yAxis, POP_DROPS, SPITTLE_SPEED * 0.4)
			FxKitArt.Puff(at, 3, SNOT, 0.35)
			FxSound.Cue(WEAPON_ID, "Sneeze", at, POP_PITCH)
		end
		return true
	end)
end

-- Nothing flies: the barrel breathes in for the wind-up, and a skin with its own jaws (the Dragon) gapes with it.
function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind ~= "Cone" then
		return nil
	end
	return { hidden = true }
end

local function noseOf(model: Model): number
	local nose = model:GetAttribute("NoseAngle")
	return if type(nose) == "number" then math.rad(nose) else 0
end

-- Rears back as it breathes in, lunges forward on the sneeze, holds a moment, then fades.
local function dragonHead(info: FxKitTypes.ShellInfo, mouth: Vector3, aim: number)
	local head = FxKitArt.Prop(HEAD_MODEL, HEAD_STUDS, info.level, info.flight + HEAD_HOLD + HEAD_FADE)
	if not head then
		return
	end
	local direction = Vector3.new(math.cos(aim), math.sin(aim), 0)
	local base = mouth + direction * HEAD_AHEAD
	local turn = aim - noseOf(head)
	local rearSide = if direction.X >= 0 then 1 else -1
	local function place(lift: number, push: number)
		local frame = CFrame.new(base + direction * push) * CFrame.Angles(0, 0, turn + lift * rearSide)
		head:PivotTo(ArenaScale.OutFrame(frame))
	end
	place(0, 0)
	FxKitArt.Fly(head, info.flight, function(t: number): CFrame
		local lift = HEAD_REAR * math.sin(t * math.pi * 0.5)
		return CFrame.new(base) * CFrame.Angles(0, 0, turn + lift * rearSide)
	end)
	FxDraw.Later(info.flight, function()
		if head.Parent then
			place(-HEAD_REAR * 0.3, HEAD_LUNGE)
		end
	end)
	FxDraw.Later(info.flight + HEAD_HOLD, function()
		FxKitArt.FadeModel(head, HEAD_FADE)
	end)
end

-- "Ah... ah..." is two rising breaths during the wind-up, then the CHOO.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Cone" then
		return nil
	end
	local first = info.samples[1]
	local mouth = FxDraw.At(first[1], first[2])
	FxFlame.Inhale(first[1], first[2], info.flight, info.style.color)
	FxSound.Cue(WEAPON_ID, "Inhale", mouth)
	FxDraw.Later(info.flight * SECOND_AH, function()
		FxSound.Cue(WEAPON_ID, "Inhale", mouth, SECOND_AH_PITCH)
	end)
	local head = FxArena.heads[info.userId]
	if head and head.has() then
		head.sneeze(FxArena.Real(info.flight))
	end
	local final = info.samples[#info.samples]
	dragonHead(info, mouth, math.atan2(final[2] - first[2], final[1] - first[1]))
	return {
		Finish = function(position: Vector3)
			FxSound.Cue(WEAPON_ID, "Sneeze", position)
			local fallback = FxArena.World(first[1], first[2], 0)
			FxDraw.Later(BUBBLE_DELAY, function()
				snotBubble(info.userId, fallback)
			end)
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = data.fx
	if type(fx) ~= "table" or type(fx.cone) ~= "table" then
		return
	end
	FxFlame.Sneeze(fx.cone, data.weaponId)
	local x, y, angle = FxDraw.Number(fx.cone.x), FxDraw.Number(fx.cone.y), FxDraw.Number(fx.cone.angle)
	if x and y and angle then
		local direction = Vector3.new(math.cos(math.rad(angle)), math.sin(math.rad(angle)), 0)
		droplets(FxDraw.At(x, y), direction, SPITTLE_COUNT, SPITTLE_SPEED)
	end
end

function Kit.Quiet(): boolean
	return true
end

return Kit
