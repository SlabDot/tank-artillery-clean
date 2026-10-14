--!strict
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local ORANGE = Color3.fromRGB(255, 150, 50)
local BLUE = Color3.fromRGB(40, 70, 170)
local STEEL = Color3.fromRGB(150, 156, 170)
local WHITE = Color3.new(1, 1, 1)
local WOOD = Color3.fromRGB(176, 108, 60)
local WOOD_DARK = Color3.fromRGB(128, 76, 42)
local KNOB = Color3.fromRGB(255, 206, 60)
local SPLINTERS = { WOOD, WOOD_DARK, Color3.fromRGB(214, 150, 96) }
local NOSE_ATTRIBUTE = "NoseAngle"
local REAR_CHARGE = 2
local RING_SECONDS = 0.45
local SPARK_SPEED = 26
local SPARK_LIFE = 0.22
local SECOND_KNOCK_PITCH = 1.12
local DOOR_SIZE = Vector3.new(2.6, 3.6, 0.3)
local DOOR_SINK = 0.6
local PANEL_SIZE = Vector3.new(1.6, 1.1, 0.12)
local KNOB_SIZE = 0.45
-- Fractions of the rear charge's wait: two knocks, then the door swings open as the charge drives through.
local KNOCK_AT = { 0.12, 0.42 }
local OPEN_AT = 0.7
local RATTLE_SECONDS = 0.1
local RATTLE_ANGLE = math.rad(7)
local SWING_ANGLE = math.rad(115)
local DOOR_FADE = 0.3
local DOOR_LINGER = 0.6
local KNOCK_STARS = 3

local Kit: FxKitTypes.Kit = {}

-- The rear charge rests with no heading of its own, so the linked pair's flight leaves it here for the door.
local headings: { [number]: number } = {}

local function charge(model: Model, x: number, color: Color3)
	SceneryParts.Ball("Charge", 1.9, color, Vector3.new(x, 0, 0), model, { material = Enum.Material.SmoothPlastic })
	SceneryParts.Part("Band", Vector3.new(0.35, 2, 2), STEEL, CFrame.new(x, 0, 0), model, {
		shape = Enum.PartType.Cylinder,
	})
	SceneryParts.Ball("Glint", 0.5, WHITE, Vector3.new(x - 0.3, 0.5, 0.8), model, { material = Enum.Material.SmoothPlastic })
end

-- The front is +X with NoseAngle 0, so FxShells flies the pair nose-first.
local function linkedPair(): Model
	local model = Instance.new("Model")
	model.Name = "LinkedCharges"
	charge(model, 1.2, ORANGE)
	charge(model, -1.2, BLUE)
	SceneryParts.Part("Link", Vector3.new(1.6, 0.5, 0.5), STEEL, CFrame.new(), model)
	model:SetAttribute(NOSE_ATTRIBUTE, 0)
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	return model
end

local function rearCharge(): Model
	local model = Instance.new("Model")
	model.Name = "RearCharge"
	charge(model, 0, BLUE)
	SceneryParts.Part("Cap", Vector3.new(0.8, 0.8, 0.8), STEEL, CFrame.new(-1.1, 0, 0), model)
	model:SetAttribute(NOSE_ATTRIBUTE, 0)
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.variant == REAR_CHARGE then
		return { build = rearCharge, trailColor = BLUE, spin = 0, scale = if info.resting then 0.6 else 0.8 }
	end
	return { build = linkedPair, trailColor = ORANGE }
end

type Door = { slab: Part, panel: Part, knob: Part, hinge: Vector3, dir: number }

local function buildDoor(x: number, y: number, dir: number, seconds: number): Door?
	local center = FxDraw.At(x, y + DOOR_SIZE.Y / 2 - DOOR_SINK)
	local slab = FxKitArt.Piece("KnockDoor", DOOR_SIZE, WOOD, CFrame.new(center), seconds)
	local panel = FxKitArt.Piece("KnockPanel", PANEL_SIZE, WOOD_DARK, CFrame.new(center), seconds)
	local knob = FxKitArt.Piece("KnockKnob", Vector3.one * KNOB_SIZE, KNOB, CFrame.new(center), seconds, {
		shape = Enum.PartType.Ball,
	})
	if not slab or not panel or not knob then
		return nil
	end
	local hinge = center - Vector3.new(dir * DOOR_SIZE.X / 2, 0, 0)
	return { slab = slab, panel = panel, knob = knob, hinge = hinge, dir = dir }
end

local function placeDoor(door: Door, swing: number, rattle: number)
	local dir = door.dir
	local frame = CFrame.new(door.hinge)
		* CFrame.Angles(0, -dir * swing, 0)
		* CFrame.new(dir * DOOR_SIZE.X / 2, 0, 0)
		* CFrame.Angles(0, 0, rattle)
	door.slab.CFrame = ArenaScale.OutFrame(frame)
	door.panel.CFrame = ArenaScale.OutFrame(frame * CFrame.new(0, DOOR_SIZE.Y * 0.18, DOOR_SIZE.Z / 2 + 0.05))
	local knob = frame * CFrame.new(dir * DOOR_SIZE.X * 0.3, -DOOR_SIZE.Y * 0.08, DOOR_SIZE.Z / 2 + 0.15)
	door.knob.CFrame = ArenaScale.OutFrame(knob)
end

-- The blue charge waits behind a little wooden door in the hole: it knocks twice, then barges through.
local function doorRider(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local spot = info.samples[1]
	local flight = math.max(info.flight, 1e-3)
	local dir = headings[info.userId] or 1
	local door = buildDoor(spot[1], spot[2], dir, flight + DOOR_LINGER)
	if not door then
		return nil
	end
	placeDoor(door, 0, 0)
	local knocks = 0
	local knockedAt = -math.huge
	return {
		Step = function(elapsed: number)
			local t = elapsed / flight
			if knocks < #KNOCK_AT and t >= KNOCK_AT[knocks + 1] then
				knocks += 1
				knockedAt = elapsed
				local at = ArenaScale.In(door.knob.Position)
				FxSound.Cue(info.weaponId, "Knock", at, if knocks == 1 then 1 else SECOND_KNOCK_PITCH)
				FxKitArt.Stars(at, KNOCK_STARS, { WHITE, KNOB }, 0.5, 2.2, 0.25)
			end
			local since = elapsed - knockedAt
			local rattle = if since < RATTLE_SECONDS
				then math.sin(since / RATTLE_SECONDS * math.pi * 2) * RATTLE_ANGLE * (1 - since / RATTLE_SECONDS)
				else 0
			local open = math.clamp((t - OPEN_AT) / (1 - OPEN_AT), 0, 1)
			placeDoor(door, SWING_ANGLE * (1 - (1 - open) ^ 3), rattle)
		end,
		Finish = function()
			placeDoor(door, SWING_ANGLE, 0)
			for _, part in { door.slab, door.panel, door.knob } do
				FxArena.Tween(part, DOOR_FADE, { Transparency = 1 }, nil, nil, DOOR_LINGER - DOOR_FADE)
			end
		end,
	}
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.variant == REAR_CHARGE then
		if info.resting then
			return doorRider(info)
		end
		local spot = info.samples[1]
		FxSound.Cue(info.weaponId, "Push", FxDraw.At(spot[1], spot[2]))
		return nil
	end
	local first, last = info.samples[1], info.samples[#info.samples]
	headings[info.userId] = if last[1] < first[1] then -1 else 1
	return nil
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	local fx = data.fx
	if not x or not y or not radius or radius <= 0 or type(fx) ~= "table" then
		return
	end
	local rear = fx.charge == REAR_CHARGE
	local color = if rear then BLUE else ORANGE
	local position = FxDraw.At(x, y)
	FxDraw.Ring(x, y, 1, radius * 0.9, RING_SECONDS, color)
	local flash = FxBlasts.GlowBall(position, radius * 0.4, color:Lerp(WHITE, 0.3), RING_SECONDS * 0.6)
	if flash then
		FxArena.Tween(flash, RING_SECONDS * 0.6, { Size = Vector3.one * radius, Transparency = 1 })
	end
	FxDraw.Spray(position, 8, { color, color:Lerp(WHITE, 0.5) }, SPARK_SPEED, true, SPARK_LIFE)
	if rear then
		FxDraw.Spray(position, 10, SPLINTERS, SPARK_SPEED * 0.8, false, 1)
	end
end

return Kit
