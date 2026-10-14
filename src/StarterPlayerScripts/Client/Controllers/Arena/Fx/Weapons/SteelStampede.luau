--!strict

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxCamera = require("../FxCamera")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")

local WEAPON_ID = "SteelStampede"
local SHELL_MODEL = "SteelStampede"
local TANK_MODEL = "SteelStampede_Skim"
local DUST = Color3.fromRGB(196, 170, 128)
local TREAD = Color3.fromRGB(70, 56, 44)
local METAL = { Color3.fromRGB(150, 155, 165), Color3.fromRGB(110, 115, 125) }
local PEBBLES = { Color3.fromRGB(150, 120, 86), Color3.fromRGB(110, 88, 62) }
local ESCORTS = 2
-- Escorts follow this many tank lengths apart, each a little further from the camera than the one ahead.
local ESCORT_GAP = 1.1
local ESCORT_DEPTH = 3
local BOB_SPEED = 22
local BOB_HEIGHT = 0.04
local LEAN = math.rad(5)
local WHEEL_SPIN = 30
-- Each tank rears back before the charge and slams its nose down, the escorts a beat after the lead.
local REAR_SECONDS = 0.28
local REAR_ANGLE = math.rad(22)
local REAR_STAGGER = 0.07
local PEBBLE_EVERY = 0.12
local TREAD_SIZE = Vector3.new(2.6, 0.25, 2)
local TREAD_SECONDS = 2.4
local SKID_PITCH = 1.3
-- One steady shot from the shell landing to the end of the charge, this much wider than the charge.
local FRAME_PAD = 50
local LANDING_LEAD = 0.35
local OPEN_SECONDS = 0.9
local LID_SECONDS = 0.45

type Tank = { model: Model, wheels: { BasePart } }

local Kit: FxKitTypes.Kit = {}

local TUNE = WeaponConfig.Weapons.SteelStampede.tune

local function wheelsOf(model: Model): { BasePart }
	local wheels = {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Name:match("Wheel%d+$") then
			table.insert(wheels, part)
		end
	end
	return wheels
end

local function roll(wheels: { BasePart }, turn: number)
	for _, wheel in wheels do
		wheel.CFrame *= CFrame.Angles(turn, 0, 0)
	end
end

local function longest(model: Model): number
	local extents = model:GetExtentsSize()
	return ArenaScale.Unstuds(math.max(extents.X, extents.Y, extents.Z))
end

-- The shell lands on its side, its lid flips off and the shell fades as the tanks roll out.
local function crackOpen(position: Vector3, studs: number, level: number?)
	local shell = FxKitArt.Prop(SHELL_MODEL, studs, level, OPEN_SECONDS)
	FxSound.Cue(WEAPON_ID, "Open", position)
	FxKitArt.Smoke(position, 6, DUST, studs / 8)
	FxCamera.Shake(1.5)
	if not shell then
		return
	end
	shell:PivotTo(CFrame.new(ArenaScale.Out(position + Vector3.new(0, studs * 0.15, 0))))
	local lid = shell:FindFirstChild("Rotate", true)
	if lid and lid:IsA("BasePart") then
		local flip = CFrame.new(0, studs * 0.4, -studs * 0.2) * CFrame.Angles(-2.2, 0, 0.5)
		local goal = ArenaScale.InFrame(lid.CFrame) * flip
		FxArena.Tween(lid, LID_SECONDS, { CFrame = goal })
	end
	FxDraw.Later(OPEN_SECONDS * 0.5, function()
		FxKitArt.FadeModel(shell, OPEN_SECONDS * 0.5)
	end)
end

local function shellRider(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local first, last = info.samples[1], info.samples[#info.samples]
	local dir = if last[1] >= first[1] then 1 else -1
	local run = TUNE.step * (TUNE.count - 1)
	local landing = FxArena.World(last[1], last[2], 0)
	local studs: number? = nil
	local framed = false
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			if body and not studs then
				studs = longest(body)
			end
			if not framed and info.flight - elapsed <= LANDING_LEAD then
				framed = true
				local center = landing + Vector3.new(dir * run / 2, 0, 0)
				local seconds = info.flight - elapsed + TUNE.gap * (TUNE.count - 1) + OPEN_SECONDS
				FxCamera.Frame(center, run + FRAME_PAD, seconds)
			end
		end,
		Finish = function(position: Vector3)
			if studs then
				crackOpen(position, studs, info.level)
			end
		end,
	}
end

-- Nose up while rearing, then slammed flat; nil once the slam is over.
local function rear(elapsed: number, delay: number): number
	local t = (elapsed - delay) / REAR_SECONDS
	if t <= 0 then
		return 0
	end
	return if t < 1 then REAR_ANGLE * math.sin(t * math.pi) else 0
end

-- A hoof-beat: each time a tank's bob bottoms out it kicks up a puff of dust behind it.
local function hoof(position: Vector3, dir: number, studs: number)
	FxKitArt.Puff(position - Vector3.new(dir * studs * 0.4, studs * 0.3, 0), 1, DUST, 0.7)
end

-- The lead tank is the projectile; two escorts follow it out of the shell, all facing the way they charge. They rear
-- back, slam down and thunder off with a hoof-beat of dust on every bob.
local function stampede(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local first, last = info.samples[1], info.samples[#info.samples]
	local dir = if last[1] >= first[1] then 1 else -1
	local turn = CFrame.Angles(0, if dir < 0 then math.pi else 0, 0)
	local escorts: { Tank } = {}
	local leadWheels: { BasePart }? = nil
	local studs = 0
	local lastElapsed, nextPebble = 0, 0
	local beats: { [number]: number } = {}
	local slammed: { [number]: boolean } = {}
	FxSound.Cue(WEAPON_ID, "Charge", FxArena.World(first[1], first[2], 0))
	local function pose(index: number, elapsed: number, at: Vector3): CFrame
		local delay = index * REAR_STAGGER
		local lean = LEAN + rear(elapsed, delay)
		if not slammed[index] and elapsed - delay >= REAR_SECONDS then
			slammed[index] = true
			FxKitArt.Smoke(at, 3, DUST, studs / 10)
		end
		local beat = math.floor((elapsed * BOB_SPEED + index) / math.pi)
		if beats[index] ~= beat then
			beats[index] = beat
			hoof(at, dir, studs)
			if index == 0 and beat % 2 == 0 then
				FxSound.Cue(WEAPON_ID, "Hoof", at)
			end
		end
		return CFrame.new(at) * turn * CFrame.Angles(0, 0, lean)
	end
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			local dt = elapsed - lastElapsed
			lastElapsed = elapsed
			if body and not leadWheels then
				leadWheels = wheelsOf(body)
				studs = longest(body)
				for _ = 1, ESCORTS do
					local model = FxKitArt.Prop(TANK_MODEL, studs, info.level, info.flight + 0.4)
					if model then
						table.insert(escorts, { model = model, wheels = wheelsOf(model) })
					end
				end
			end
			local bob = Vector3.new(0, math.abs(math.sin(elapsed * BOB_SPEED)) * BOB_HEIGHT * studs, 0)
			if body then
				body:PivotTo(ArenaScale.OutFrame(pose(0, elapsed, position + bob)))
				roll(leadWheels or {}, dt * WHEEL_SPIN * dir)
			end
			local arena = position - FxArena.origin
			local lift = arena.Y - Terrain.HeightAt(FxArena.heights, arena.X)
			for index, escort in escorts do
				local x = arena.X - dir * studs * ESCORT_GAP * index
				if (x - first[1]) * dir < 0 then
					x = first[1]
				end
				local ground = Terrain.HeightAt(FxArena.heights, x) + lift
				local wobble = Vector3.new(0, math.abs(math.sin(elapsed * BOB_SPEED + index)) * BOB_HEIGHT * studs, 0)
				local at = FxArena.World(x, ground, -ESCORT_DEPTH * index) + wobble
				escort.model:PivotTo(ArenaScale.OutFrame(pose(index, elapsed, at)))
				roll(escort.wheels, dt * WHEEL_SPIN * dir)
			end
			if elapsed >= nextPebble then
				nextPebble = elapsed + PEBBLE_EVERY
				FxDraw.Spray(position - Vector3.new(dir * studs * 0.5, 0, 0), 2, PEBBLES, 12, false, 0.6)
			end
		end,
		Finish = function(position: Vector3)
			FxSound.Cue(WEAPON_ID, "Open", position, SKID_PITCH)
			FxKitArt.Smoke(position + Vector3.new(dir * studs * 0.5, 0, 0), 5, DUST, math.max(studs, 1) / 8)
			for _, escort in escorts do
				FxKitArt.FadeModel(escort.model, 0.3)
				FxKitArt.Smoke(ArenaScale.In(escort.model:GetPivot().Position), 3, DUST, 0.6)
			end
		end,
	}
end

-- A dark tread scar pressed into the ground at each blast, fading after the herd has gone.
local function treadMark(x: number)
	local surface = Terrain.HeightAt(FxArena.heights, x)
	local mark = FxKitArt.Piece("Tread", TREAD_SIZE, TREAD, CFrame.new(FxDraw.At(x, surface + 0.05)), TREAD_SECONDS, {
		transparency = 0.25,
	})
	if mark then
		FxArena.Tween(mark, TREAD_SECONDS * 0.4, { Transparency = 1 }, nil, nil, TREAD_SECONDS * 0.6)
	end
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return if info.kind == "Skim" then { spin = 0, trail = false } else nil
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Skim" then
		return stampede(info)
	end
	if info.kind == "Shell" and not info.resting then
		return shellRider(info)
	end
	return nil
end

-- Every blast along the charge stamps the ground: a tread scar, a burst of dust to both sides and kicked-up pebbles.
function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	local fx = data.fx
	if not x or not y or not radius or radius <= 0 or type(fx) ~= "table" or type(fx.tooth) ~= "number" then
		return
	end
	local top = FxDraw.At(x, Terrain.HeightAt(FxArena.heights, x))
	treadMark(x)
	FxKitArt.Smoke(top, 2 + fx.tooth, DUST, radius / 6)
	FxDraw.Spray(top, 4 + fx.tooth, PEBBLES, radius * 3, false, 0.9)
	if fx.tooth == 1 then
		FxDraw.Spray(top, 6, METAL, radius * 3.5, false, 0.8)
	end
end

return Kit
