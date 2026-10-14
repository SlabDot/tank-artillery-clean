--!strict
local RunService = game:GetService("RunService")

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local CYAN = Color3.fromRGB(90, 225, 255)
local WATER = { CYAN, Color3.fromRGB(190, 245, 255), Color3.new(1, 1, 1) }
local WHITE = Color3.new(1, 1, 1)
local INK = Color3.fromRGB(30, 50, 70)
local FLIGHT_SCALE = 0.6
local HOVER_SCALE = 1.8
local GROW_SECONDS = 0.25
local BOB_SPEED = 4
local BOB_HEIGHT = 0.35
local RING_SIZE = Vector3.new(0.15, 8, 8)
local SPLASH_SPEED = 28
local POP_SECONDS = 0.6
local ARM_LEAD = 0.3
local ARM_GAP = 0.15
local JIGGLE = 0.06
local JIGGLE_SPEED = 9
local NERVOUS_LEAD = 0.45
local NERVOUS_JIGGLE = 0.14
local NERVOUS_SPEED = 30
local NERVOUS_SWELL = 0.18
local EYE_SHIFT = 0.25
local EYE_WANDER_SPEED = 1.7
local EYE_FOLLOW = 0.25
local FLOATERS = 4
local FLOAT_SECONDS = 1.1
local FLOAT_RISE = 9
local FLOAT_SWAY = 1.2

local TUNE = WeaponConfig.Weapons.BubbleTrouble.tune
local HOVER = TUNE.hover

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

local function smilingBubble(): Model
	local model = Instance.new("Model")
	model.Name = "SmilingBubble"
	local glass = { material = Enum.Material.Glass, transparency = 0.45 }
	SceneryParts.Blob("Bubble", Vector3.one * 4, CYAN, CFrame.new(), model, glass)
	SceneryParts.Ball("Shine", 0.7, WHITE, Vector3.new(-1, 1, 1.3), model, { material = Enum.Material.SmoothPlastic })
	for _, side in { -1, 1 } do
		SceneryParts.Ball("Eye", 0.45, INK, Vector3.new(side * 0.6, 0.45, 1.8), model)
	end
	for index = 0, 4 do
		local theta = math.rad(210 + 30 * index)
		SceneryParts.Ball("Smile", 0.3, INK, Vector3.new(math.cos(theta) * 0.8, 0.1 + math.sin(theta) * 0.8, 1.8), model)
	end
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Bubble" then
		return { build = smilingBubble, scale = HOVER_SCALE, spin = 0, trail = false }
	end
	return { scale = FLIGHT_SCALE, trailColor = CYAN, spin = 1 }
end

-- Where the bubble's eyes look: at the nearest other tank inside its trigger range, so it reads as "it has seen
-- you"; with nobody close they wander.
local function lookAt(info: FxKitTypes.ShellInfo, x: number, y: number, elapsed: number): Vector3
	local best: Vector3? = nil
	local bestDistance = TUNE.trigger
	for userId, spot in FxArena.tankSpots do
		if userId ~= info.userId and spot.alive then
			local offset = Vector3.new(spot.x - x, spot.y - y, 0)
			if offset.Magnitude <= bestDistance then
				best, bestDistance = offset, offset.Magnitude
			end
		end
	end
	if best and best.Magnitude > 1e-3 then
		return best.Unit
	end
	return Vector3.new(math.sin(elapsed * EYE_WANDER_SPEED), math.sin(elapsed * EYE_WANDER_SPEED * 0.7) * 0.4, 0)
end

type Face = { mesh: SpecialMesh, base: Vector3, eyes: { { part: BasePart, offset: Vector3 } }, scale: number }

local function readFace(body: Model): Face?
	local bubble = body:FindFirstChild("Bubble")
	local mesh = bubble and bubble:FindFirstChildOfClass("SpecialMesh")
	if not mesh then
		return nil
	end
	local pivot = body:GetPivot()
	local eyes = {}
	for _, part in body:GetChildren() do
		if part:IsA("BasePart") and part.Name == "Eye" then
			table.insert(eyes, { part = part, offset = pivot:PointToObjectSpace(part.Position) })
		end
	end
	return { mesh = mesh, base = mesh.Scale, eyes = eyes, scale = body:GetScale() }
end

-- Swells up, jiggles like jelly while it bobs, watches the nearest tank in range, and wobbles nervously just
-- before it pops.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local folder = FxDraw.Folder()
	if info.kind ~= "Bubble" or not folder then
		return nil
	end
	local spot = info.samples[1]
	local base = spot[2] - HOVER
	local ring = SceneryParts.Part(
		"BubbleRing",
		RING_SIZE * 0.3,
		CYAN,
		CFrame.new(FxArena.World(spot[1], base + 0.2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		folder,
		{ material = Enum.Material.SmoothPlastic, transparency = 0.35, shape = Enum.PartType.Cylinder }
	)
	FxArena.Tween(ring, GROW_SECONDS, { Size = RING_SIZE })
	local where = FxDraw.At(spot[1], spot[2])
	FxSound.Cue(info.weaponId, "Swell", where)
	local beeps = { GROW_SECONDS, math.max(GROW_SECONDS + ARM_GAP, info.flight - ARM_LEAD) }
	local beeped = 0
	local scale: number? = nil
	local face: Face? = nil
	local gaze = Vector3.zero
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			local due = beeps[beeped + 1]
			if due and elapsed >= due and due < info.flight then
				beeped += 1
				FxSound.Cue(info.weaponId, "Arm", where, 1 + 0.2 * (beeped - 1))
			end
			ring.Transparency = 0.35 + 0.3 * (0.5 + 0.5 * math.sin(elapsed * BOB_SPEED * 2))
			if not body then
				return
			end
			local bob = Vector3.new(0, math.sin(elapsed * BOB_SPEED) * BOB_HEIGHT, 0)
			body:PivotTo(body:GetPivot() + ArenaScale.Vector(bob))
			if elapsed < GROW_SECONDS then
				scale = scale or body:GetScale()
				body:ScaleTo((scale :: number) * (0.25 + 0.75 * elapsed / GROW_SECONDS))
				return
			end
			if not face then
				if scale then
					body:ScaleTo(scale :: number)
				end
				face = readFace(body)
			end
			local current = face
			if not current then
				return
			end
			local nervous = math.clamp(1 - (info.flight - elapsed) / NERVOUS_LEAD, 0, 1)
			local amount = JIGGLE + (NERVOUS_JIGGLE - JIGGLE) * nervous
			local wobble = math.sin(elapsed * (JIGGLE_SPEED + (NERVOUS_SPEED - JIGGLE_SPEED) * nervous)) * amount
			local swell = 1 + NERVOUS_SWELL * nervous * nervous
			current.mesh.Scale = current.base * Vector3.new(1 + wobble, 1 - wobble, 1) * swell
			gaze = gaze:Lerp(lookAt(info, spot[1], spot[2], elapsed), EYE_FOLLOW)
			local pivot = body:GetPivot()
			for _, eye in current.eyes do
				local offset = eye.offset * Vector3.new(1 + wobble, 1 - wobble, 1) * swell
				eye.part.CFrame = pivot * CFrame.new(offset + ArenaScale.Vector(gaze * EYE_SHIFT * current.scale))
			end
		end,
		Finish = function()
			ring:Destroy()
		end,
	}
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.bubble == true
end

-- The after-beat: a few tiny bubbles drift up out of the pop, swaying, and burst one after another.
local function floaters(position: Vector3, radius: number)
	local rng = FxArena.rng
	local glass = { material = Enum.Material.Glass, transparency = 0.4, shape = Enum.PartType.Ball }
	local list = {}
	for index = 1, FxArena.Count(FLOATERS) do
		local size = rng:NextNumber(0.6, 1.2)
		local start = position + Vector3.new(rng:NextNumber(-0.4, 0.4) * radius, 0, 0.5)
		local life = FLOAT_SECONDS * (0.55 + 0.45 * index / FLOATERS)
		local seconds = FxArena.Real(life) + 0.2
		local part = FxKitArt.Piece("Floater", Vector3.one * size, CYAN, CFrame.new(start), seconds, glass)
		if part then
			local phase = rng:NextNumber(0, 6)
			table.insert(list, { part = part, start = start, life = life / FLOAT_SECONDS, phase = phase })
		end
	end
	animate(FLOAT_SECONDS, function(t: number): boolean
		for _, floater in list do
			local part = floater.part
			if part.Parent then
				local risen = math.min(t / floater.life, 1)
				local sway = math.sin(risen * 9 + floater.phase) * FLOAT_SWAY
				local at = floater.start + Vector3.new(sway, FLOAT_RISE * risen, 0)
				part.CFrame = CFrame.new(ArenaScale.Out(at))
				if risen >= 1 then
					FxSound.Cue("BubbleTrouble", "Floater", at, 0.9 + floater.life * 0.3)
					FxDraw.Spray(at, 3, WATER, 8, false, 0.4)
					part:Destroy()
				end
			end
		end
		return true
	end)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local position = FxDraw.At(x, y)
	local pop = FxBlasts.GlowBall(position, 4, CYAN, POP_SECONDS * 0.4)
	if pop then
		pop.Transparency = 0.4
		FxArena.Tween(pop, POP_SECONDS * 0.4, { Size = Vector3.one * radius * 0.8, Transparency = 1 })
	end
	FxDraw.Ring(x, y, 1, radius, POP_SECONDS, CYAN)
	FxDraw.Ring(x, y, 0.5, radius * 0.7, POP_SECONDS * 0.8, WHITE)
	FxDraw.Spray(position, 16, WATER, SPLASH_SPEED, false, 1)
	floaters(position, radius)
end

return Kit
