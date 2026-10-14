--!strict
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local SceneryParts = require("../SceneryParts")
local FxKitArt = require("../FxKitArt")
local FxSound = require("../FxSound")

local LAVENDER = Color3.fromRGB(196, 168, 245)
local PASTELS = {
	Color3.fromRGB(255, 182, 210),
	Color3.fromRGB(170, 236, 200),
	Color3.fromRGB(160, 210, 255),
	Color3.fromRGB(255, 236, 150),
	Color3.fromRGB(214, 180, 255),
}
local INK = Color3.fromRGB(60, 44, 70)
local DUST = Color3.fromRGB(214, 200, 176)
local GRAINS = { Color3.fromRGB(226, 214, 190), Color3.fromRGB(190, 176, 150) }
local FUR = { LAVENDER, Color3.fromRGB(240, 232, 255), Color3.fromRGB(176, 150, 230) }
local PAW_EVERY = 0.16
local PATTER_PITCH_STEP = 0.06
local EAR_LEAD = 0.45
-- Studs of drawn capsule per stud of the weapon's shell size (FxShells' size scale times its model size).
local BODY_PER_SIZE = 4.4
local EAR_SIZE = Vector3.new(0.06, 0.2, 0.18)
local EAR_SPREAD = 0.17
local EAR_LIFT = 0.3
local SHIVER = 0.35
local SHIVER_SPEED = 45
local FUR_TUFTS = 10
local FUR_SPEED = 14
local TAIL_BASE = Vector3.new(0.38, -0.22, 0)
local TAIL_SIZE = Vector3.new(0.13, 0.55, 0.13)
local TAIL_SPEED = 14
local TAIL_SWING = 0.7
local SWAY_SPEED = 6
local SWAY = 0.35
local PAW_SECONDS = 1

local Kit: FxKitTypes.Kit = {}

local function pastel(index: any): Color3
	return PASTELS[if type(index) == "number" then index else 1] or PASTELS[1]
end

local function pellet(color: Color3): Model
	return FxKitArt.Body("Pellet", function(model: Model): BasePart
		local ball = SceneryParts.Ball("Pellet", 1, color, Vector3.zero, model)
		for _, side in { -1, 1 } do
			local ear = CFrame.new(side * 0.28, 0.42, 0) * CFrame.Angles(0, 0, -side * 0.5)
			SceneryParts.Part("Ear", Vector3.new(0.3, 0.3, 0.3), color, ear, model)
			SceneryParts.Ball("Eye", 0.14, INK, Vector3.new(side * 0.17, 0.08, 0.45), model)
		end
		SceneryParts.Part("Tail", TAIL_SIZE, color, CFrame.new(TAIL_BASE), model)
		return ball
	end)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Pellet" then
		local color = pastel(info.variant)
		return {
			build = function(): Model
				return pellet(color)
			end,
			trailColor = color,
			spin = 0,
		}
	end
	return { trailColor = LAVENDER }
end

-- Each kitten pellet sways as it drops, righting itself like a falling cat, with its tail swishing.
local function kitten(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local phase = (info.variant or 1) * 1.3
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			if not body then
				return
			end
			local pivot = body:GetPivot() * CFrame.Angles(0, 0, math.sin(elapsed * SWAY_SPEED + phase) * SWAY)
			body:PivotTo(pivot)
			local tail = body:FindFirstChild("Tail")
			if tail and tail:IsA("BasePart") then
				local swing = -0.6 + math.sin(elapsed * TAIL_SPEED + phase) * TAIL_SWING
				local root = CFrame.new(ArenaScale.Vector(TAIL_BASE * body:GetScale()))
				local base = pivot * root * CFrame.Angles(0, 0, swing)
				tail.CFrame = base * CFrame.new(0, tail.Size.Y / 2, 0)
			end
		end,
	}
end

local function ears(body: number): ({ BasePart }, (position: Vector3, grown: number) -> ())
	local folder = FxDraw.Folder()
	local parts: { BasePart } = {}
	if folder then
		for _ = 1, 2 do
			table.insert(parts, SceneryParts.Wedge("CatEar", EAR_SIZE * 0.1, LAVENDER, CFrame.new(), folder))
		end
	end
	local function place(position: Vector3, grown: number)
		for index, ear in parts do
			local side = if index == 1 then -1 else 1
			local spot = position + Vector3.new(side * EAR_SPREAD, EAR_LIFT, 0.1) * body
			ear.Size = ArenaScale.Vector(EAR_SIZE * body * math.max(grown, 0.1))
			-- A wedge's triangular faces are its X sides; a quarter turn shows one to the camera.
			local turn = CFrame.Angles(0, 0, side * -0.25) * CFrame.Angles(0, side * math.pi / 2, 0)
			ear.CFrame = CFrame.new(ArenaScale.Out(spot)) * turn
		end
	end
	return parts, place
end

local function furBurst(position: Vector3)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(FUR_TUFTS) do
		local theta = rng:NextNumber(0, math.pi * 2)
		FxBits.Spawn({
			position = position,
			velocity = Vector3.new(math.cos(theta), math.sin(theta), 0) * FUR_SPEED * rng:NextNumber(0.5, 1),
			size = Vector3.new(0.18, rng:NextNumber(0.5, 0.9), 0.18),
			color = FxArena.Pick(FUR),
			life = rng:NextNumber(0.6, 1),
			gravity = 4,
			neon = false,
			grounded = false,
		})
	end
end

-- Near the top of its arc the capsule grows cat ears and shivers, then bursts in a puff of fur.
local function capsule(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local opened = FxKitArt.EndedInAir(info.samples)
	local earParts: { BasePart } = {}
	local placeEars: ((Vector3, number) -> ())? = nil
	local earsFrom = info.flight - EAR_LEAD
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if not opened or elapsed < earsFrom then
				return
			end
			if not placeEars then
				earParts, placeEars = ears(info.style.size * BODY_PER_SIZE)
			end
			local grown = math.clamp((elapsed - earsFrom) / (EAR_LEAD * 0.4), 0, 1)
			local place = placeEars
			if place then
				place(position, grown)
			end
			if body then
				local shiver = math.sin(elapsed * SHIVER_SPEED) * SHIVER * grown
				body:PivotTo(body:GetPivot() * CFrame.Angles(0, 0, shiver))
			end
		end,
		Finish = function(position: Vector3)
			for index, ear in earParts do
				local side = if index == 1 then -1 else 1
				local from = ArenaScale.InFrame(ear.CFrame)
				local flung = from * CFrame.Angles(0, 0, side * 2) + Vector3.new(side * 3, 3, 0)
				FxArena.Tween(ear, 0.4, { CFrame = flung, Transparency = 1 })
				task.delay(0.5, ear.Destroy, ear)
			end
			if opened then
				FxKitArt.Puff(position, 6, LAVENDER, 0.6)
				furBurst(position)
				FxKitArt.Paw(position, LAVENDER, 1.2, 0.5, false)
				FxSound.Cue(info.weaponId, "Open", position)
				FxSound.Cue(info.weaponId, "Mew", position)
			end
		end,
	}
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Pellet" then
		return kitten(info)
	end
	local paws = FxKitArt.Every(PAW_EVERY, function(position: Vector3)
		FxKitArt.Paw(position, LAVENDER, 0.45, 0.5, false)
	end)
	return FxKitArt.Combine(paws, capsule(info))
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.pellet ~= nil
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	local fx = data.fx
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	if type(fx) ~= "table" then
		FxKitArt.Paw(center + Vector3.new(0, radius * 0.3, 0), LAVENDER, radius * 0.45, PAW_SECONDS, false)
		furBurst(center)
		return
	end
	local index = if type(fx.pellet) == "number" then fx.pellet else 1
	FxSound.Cue(data.weaponId, "Patter", center, 1 + (index - 1) * PATTER_PITCH_STEP)
	FxKitArt.Paw(center + Vector3.new(0, radius * 0.25, 0), pastel(fx.pellet), radius * 0.4, PAW_SECONDS, false)
	FxKitArt.Puff(center, 8, DUST, radius / 8)
	FxDraw.Spray(center, 8, GRAINS, radius * 2.2, false, 0.9)
end

return Kit
