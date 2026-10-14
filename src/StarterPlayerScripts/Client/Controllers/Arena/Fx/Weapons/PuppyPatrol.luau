--!strict
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local SceneryParts = require("../SceneryParts")
local FxKitArt = require("../FxKitArt")
local FxSound = require("../FxSound")

local ORANGE = Color3.fromRGB(255, 146, 56)
local CREAM = Color3.fromRGB(255, 232, 196)
local NOSE = Color3.fromRGB(60, 40, 40)
local NOSE_GLOW = Color3.fromRGB(90, 190, 255)
local WHITE = Color3.new(1, 1, 1)
local PUFF_EVERY = 0.16
local NOSE_SIZE = 0.9
local NOSE_AHEAD = 1.6
local EAR_SIZE = Vector3.new(0.5, 1.1, 0.4)
local EAR_UP = 1.4
local EAR_SPREAD = 0.7
local EAR_FLAP = 0.6
local EAR_FLAP_SPEED = 30
local TAIL_SIZE = Vector3.new(0.35, 1.6, 0.35)
local TAIL_BACK = 1.4
local WAG_SPEED = 28
local WAG_ANGLE = math.rad(40)
local SNIFF_GAP = 0.12
local SNIFF_RISE = 1.15
local SNIFF_SECONDS = 0.35
local SNIFF_BOB = 0.35
local SNIFF_SPEED = 45
local SNIFF_WISPS = 4
local DASH_EVERY = 0.05
local DASH_SIZE = Vector3.new(0.18, 0.18, 2.2)
local DASH_SECONDS = 0.22
local BARK_PITCH = 0.75
local BONE_RISE = 7
local BONE_SECONDS = 1.1

local Kit: FxKitTypes.Kit = {}

type Perk = { nose: Part, ears: { Part }, tail: Part, at: number }

local function perkUp(position: Vector3, elapsed: number): Perk?
	local folder = FxDraw.Folder()
	if not folder then
		return nil
	end
	local nose = SceneryParts.Ball("Nose", NOSE_SIZE, NOSE, position, folder)
	if not FxArena.quality.low then
		local light = Instance.new("PointLight")
		light.Color = NOSE_GLOW
		light.Range = ArenaScale.Studs(10)
		light.Brightness = 1
		light.Parent = nose
	end
	local ears = {}
	for _ = 1, 2 do
		table.insert(ears, SceneryParts.Part("Ear", EAR_SIZE, ORANGE, CFrame.new(position), folder))
	end
	local tail = SceneryParts.Part("Tail", TAIL_SIZE, ORANGE, CFrame.new(position), folder)
	FxDraw.Ring(position.X - FxArena.origin.X, position.Y - FxArena.origin.Y, 1, 6, 0.4, NOSE_GLOW)
	return { nose = nose, ears = ears, tail = tail, at = elapsed }
end

-- Little puffs of air pulled into the nose: the sniff before the chase.
local function sniffWisps(position: Vector3)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(SNIFF_WISPS) do
		local theta = rng:NextNumber(0, math.pi * 2)
		local from = position + Vector3.new(math.cos(theta), math.sin(theta), 0) * 3
		local wisp = FxKitArt.Piece("Sniff", Vector3.one * 0.5, WHITE, CFrame.new(from), SNIFF_SECONDS, {
			shape = Enum.PartType.Ball,
			transparency = 0.3,
		})
		if wisp then
			local goal = { Position = position, Size = Vector3.one * 0.1, Transparency = 1 }
			FxArena.Tween(wisp, SNIFF_SECONDS, goal, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		end
	end
end

local function follow(perk: Perk, elapsed: number, position: Vector3, heading: Vector3)
	local since = elapsed - perk.at
	local bob = if since < SNIFF_SECONDS then math.abs(math.sin(since * SNIFF_SPEED)) * SNIFF_BOB else 0
	local front = Vector3.new(0, 0, FxDraw.FrontZ)
	perk.nose.CFrame = CFrame.new(ArenaScale.Out(position + heading * NOSE_AHEAD + Vector3.new(0, bob, 0) + front))
	local flap = math.sin(elapsed * EAR_FLAP_SPEED) * EAR_FLAP
	for index, ear in perk.ears do
		local side = if index == 1 then -1 else 1
		local spot = position + Vector3.new(side * EAR_SPREAD, EAR_UP, FxDraw.FrontZ * 0.5)
		ear.CFrame = CFrame.new(ArenaScale.Out(spot)) * CFrame.Angles(0, 0, -side * (0.25 + flap * 0.4))
	end
	local back = if heading.Magnitude > 1e-3 then -heading else Vector3.yAxis
	local wag = math.sin(elapsed * WAG_SPEED) * WAG_ANGLE
	local root = position + back * TAIL_BACK + front * 0.5
	local up = math.atan2(back.Y, back.X) - math.pi / 2 + math.pi / 4
	local tail = CFrame.new(root) * CFrame.Angles(0, 0, up + wag) * CFrame.new(0, TAIL_SIZE.Y / 2, 0)
	perk.tail.CFrame = ArenaScale.OutFrame(tail)
end

-- Short white speed lines behind the puppy once it has a scent: the zoom.
local function dash(position: Vector3, heading: Vector3)
	if heading.Magnitude < 1e-3 then
		return
	end
	local rng = FxArena.rng
	local side = Vector3.new(-heading.Y, heading.X, 0)
	local spot = position - heading * 2.2 + side * rng:NextNumber(-1, 1)
	local cframe = CFrame.lookAt(spot, spot + heading)
	local line = FxKitArt.Piece("Dash", DASH_SIZE, WHITE, cframe, DASH_SECONDS, { transparency = 0.2 })
	if line then
		FxArena.Tween(line, DASH_SECONDS, { Size = DASH_SIZE * Vector3.new(0.4, 0.4, 0.3), Transparency = 1 })
	end
end

function Kit.Look(): FxKitTypes.Look?
	return { spin = 0 }
end

-- The server sends the sample where the puppy sniffs an enemy as its variant: there it stops to sniff, ears up and
-- tail wagging, then zooms off toward them.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local turnAt = info.variant
	local perk: Perk? = nil
	local last: Vector3? = nil
	local nextDash = 0
	local puffs = FxKitArt.Every(PUFF_EVERY, function(position: Vector3)
		FxKitArt.Paw(position + Vector3.new(0, 0, -1), CREAM, 0.5, 0.5, false)
	end)
	return FxKitArt.Combine(puffs, {
		Step = function(elapsed: number, position: Vector3)
			local previous = last or position
			last = position
			local heading = if (position - previous).Magnitude > 1e-3 then (position - previous).Unit else Vector3.zero
			if turnAt and not perk and FxKitArt.SampleAt(elapsed) >= turnAt then
				perk = perkUp(position, elapsed)
				sniffWisps(position + heading * NOSE_AHEAD)
				FxSound.Cue(info.weaponId, "Sniff", position)
				FxDraw.Later(SNIFF_GAP, function()
					FxSound.Cue(info.weaponId, "Sniff", position, SNIFF_RISE)
				end)
				FxDraw.Later(SNIFF_SECONDS, function()
					FxSound.Cue(info.weaponId, "Sniff", position, BARK_PITCH)
				end)
			end
			local current = perk
			if not current then
				return
			end
			follow(current, elapsed, position, heading)
			if elapsed - current.at > SNIFF_SECONDS and elapsed >= nextDash then
				nextDash = elapsed + DASH_EVERY
				dash(position, heading)
			end
		end,
		Finish = function()
			local current = perk
			if current then
				current.nose:Destroy()
				current.tail:Destroy()
				for _, ear in current.ears do
					ear:Destroy()
				end
			end
		end,
	})
end

-- A dog bone pops out of the crater, flips and drops back: good boy.
local function bone(position: Vector3)
	local folder = FxDraw.Folder()
	if not folder then
		return
	end
	local model = Instance.new("Model")
	model.Name = "PuppyBone"
	local shaft = SceneryParts.Part("Shaft", Vector3.new(2.4, 0.6, 0.6), CREAM, CFrame.new(), model)
	for _, x in { -1.2, 1.2 } do
		for _, y in { -0.35, 0.35 } do
			SceneryParts.Ball("Knob", 0.75, CREAM, Vector3.new(x, y, 0), model)
		end
	end
	model.PrimaryPart = shaft
	model.Parent = folder
	FxSound.Cue("PuppyPatrol", "Bone", position)
	task.delay(FxArena.Real(BONE_SECONDS) + 0.1, model.Destroy, model)
	local spin = if FxArena.rng:NextNumber() < 0.5 then -1 else 1
	FxKitArt.Fly(model, BONE_SECONDS, function(t: number): CFrame
		local lift = BONE_RISE * 4 * t * (1 - t)
		return CFrame.new(position + Vector3.new(spin * t * 2, lift, 0)) * CFrame.Angles(0, 0, spin * t * math.pi * 3)
	end)
	FxDraw.Later(BONE_SECONDS * 0.7, function()
		FxKitArt.FadeModel(model, BONE_SECONDS * 0.3)
	end)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	FxKitArt.Paw(FxDraw.At(x, y + radius * 0.3), ORANGE, radius * 0.45, 0.8, false)
	FxKitArt.Stars(center, 5, { ORANGE, CREAM }, 0.8, radius * 0.9, 0.28)
	FxDraw.Later(0.25, function()
		bone(center + Vector3.new(0, 1, 0))
	end)
end

return Kit
