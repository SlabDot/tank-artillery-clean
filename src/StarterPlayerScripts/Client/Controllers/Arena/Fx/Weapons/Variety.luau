--!strict
local Workspace = game:GetService("Workspace")

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxCamera = require("../FxCamera")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

type Ball = { model: string, color: Color3, splash: { Color3 } }
type Bones = {
	up: Bone?,
	down: Bone?,
	eye: Bone?,
	upperLid: Bone?,
	lowerLid: Bone?,
	head: Bone?,
	-- Each bone's local axis for the model's X (nod) and Z (face-on roll), found once from its rest pose.
	nod: { [Bone]: Vector3 },
	roll: { [Bone]: Vector3 },
}

-- The server's `variant`: 1 red (grinning chomper), 2 yellow (happy bouncer), 3 pink (crybaby), 4 blue (angry
-- charger). Each authored model in Assets/WeaponModels has its face on +Z.
local RED, YELLOW, PINK, BLUE = 1, 2, 3, 4
local BALLS: { Ball } = {
	{
		model = "Variety_Red",
		color = Color3.fromRGB(230, 40, 40),
		splash = { Color3.fromRGB(255, 70, 60), Color3.fromRGB(255, 255, 255), Color3.fromRGB(200, 20, 30) },
	},
	{
		model = "Variety_Yellow",
		color = Color3.fromRGB(255, 220, 40),
		splash = { Color3.fromRGB(255, 230, 70), Color3.fromRGB(255, 250, 180), Color3.fromRGB(255, 180, 30) },
	},
	{
		model = "Variety_Pink",
		color = Color3.fromRGB(240, 90, 180),
		splash = { Color3.fromRGB(120, 200, 255), Color3.fromRGB(255, 120, 200), Color3.fromRGB(180, 230, 255) },
	},
	{
		model = "Variety_Blue",
		color = Color3.fromRGB(30, 60, 200),
		splash = { Color3.fromRGB(40, 80, 230), Color3.fromRGB(120, 160, 255), Color3.fromRGB(20, 30, 120) },
	},
}
local CONFETTI = {
	BALLS[RED].color,
	BALLS[YELLOW].color,
	BALLS[PINK].color,
	Color3.fromRGB(70, 110, 240),
	Color3.new(1, 1, 1),
}
local WHITE = Color3.new(1, 1, 1)
local TEETH = Color3.fromRGB(255, 252, 240)
local GUM = Color3.fromRGB(200, 30, 50)
local GLINTS = { WHITE, Color3.fromRGB(255, 200, 200), Color3.fromRGB(255, 90, 80) }
local HAPPY = { Color3.fromRGB(255, 236, 110), Color3.fromRGB(255, 250, 190), Color3.fromRGB(255, 200, 60) }
local SMILEY = Color3.fromRGB(255, 220, 40)
local INK = Color3.fromRGB(70, 40, 20)
local TEAR = Color3.fromRGB(150, 210, 255)
local WATER = { TEAR, Color3.fromRGB(200, 236, 255), Color3.fromRGB(110, 180, 245) }
local STEAM = Color3.fromRGB(235, 240, 250)
local DUST = Color3.fromRGB(190, 160, 120)
local ROCKS = { Color3.fromRGB(120, 100, 80), Color3.fromRGB(90, 76, 62), Color3.fromRGB(150, 130, 105) }
local DARK_SMOKE = Color3.fromRGB(60, 66, 90)
local RAGE = Color3.fromRGB(255, 80, 60)
local IMPACT = { WHITE, RAGE, Color3.fromRGB(120, 160, 255) }
local WOBBLE_DEGREES = 12
local WOBBLE_SPEED = 9
local ANGRY_WOBBLE_SPEED = 22
local ANGRY_WOBBLE_DEGREES = 6
local SOB_DEGREES = 2.5
local SOB_SPEED = 34
local CHARGE_LEAN = 0.3
local SPLASH_BITS = 12
local SPLASH_SPEED = 14
local SPLASH_SIZE = 0.45
local SPLASH_LIFE = 0.7
local SMALL_SHARE = 0.4
local GLINT_EVERY = 0.07
local GLINT_SPEED = 3
local GLINT_SIZE = 0.3
local JAW_SECONDS = 0.5
local JAW_TEETH = 4
local THIN = 0.3
local BITE_SCALE = 1.5
local BITE_PITCH_STEP = 0.18
local STAR_SECONDS = 0.6
local SQUASH_SECONDS = 0.16
local SQUASH = 0.35
local BOUNCE_PITCH_STEP = 0.15
local HAPPY_EVERY = 0.05
local SMILE_SECONDS = 0.7
local SMILE_RISE = 2.5
local SMILE_DOTS = 5
local SNIFFLE_EVERY = 0.1
local SNIFFLE_SIZE = 0.18
local SNIFFLE_FLING = 4
local SNIFFLE_LIFE = 0.35
local TEAR_SCALE = 0.45
local PUDDLE_SECONDS = 1
local TEAR_PUDDLE = 0.6
local STEAM_EVERY = 0.14
local DUST_EVERY = 0.09
local RUMBLE_EVERY = 0.5
local RING_SECONDS = 0.4
local RAM_RING_SECONDS = 0.5
local RAM_SHAKE = 1.2
local SCALE_EPSILON = 0.004

local CHOMP_SLOW = 7
local CHOMP_FAST = 18
local CHOMP_RUSH_SECONDS = 0.6
local CHOMP_OPEN = 0.32
local SMILE_SPEED = 8
local SMILE_OPEN = 0.1
local EYE_BOB = 0.08
local BLINK_SECONDS = 0.14
local BLINK_ANGLE = 0.55
local HAPPY_BLINK_EVERY = 1.5
local SAD_BLINK_EVERY = 1.1
local SAD_DROOP = 0.22
local SOB_QUIVER = 0.07
local SOB_OPEN = 0.1
local ANGRY_SQUINT = 0.32
local ANGRY_LOWER = 0.18
local ANGRY_SHIVER = 0.05
local ANGRY_SHIVER_SPEED = 46
local ANGRY_GRIT = 0.04

local POP_SECONDS = 0.24
local POP_FROM = 0.35
local POP_STRETCH = 0.3
local POP_STREAK_SECONDS = 0.35
local POP_STREAK_WIDTH = 0.9
local VOLLEY_WINDOW = 0.6
local CONFETTI_BITS = 22
local CONFETTI_SPEED = 16
local CONFETTI_LIFE = 1.1
local PARTY_STARS = 8
local PARTY_STAR_REACH = 5
local PARTY_SHAKE = 0.5
local PARTY_SHARE = 0.5

local Kit: FxKitTypes.Kit = {}

local volleyAt: { [number]: number } = {}

-- A ball in a party volley comes with its variant plus VOLLEY_LOOK (Behaviors/Variety).
local VOLLEY_LOOK = 4

local function variantOf(variant: any): number
	local ball = if type(variant) == "number" and variant > VOLLEY_LOOK then variant - VOLLEY_LOOK else variant
	return if type(ball) == "number" and BALLS[ball] then ball else RED
end

local function isParty(info: FxKitTypes.ShellInfo): boolean
	return type(info.variant) == "number" and info.variant > VOLLEY_LOOK
end

-- A real tear from the crybaby: a glassy drop that falls round end first.
local function teardrop(): Model
	local model = FxKitArt.Body("Tear", function(model: Model): BasePart
		local glossy = { material = Enum.Material.Glass, transparency = 0.1 }
		local drop = SceneryParts.Ball("Drop", 1, TEAR, Vector3.zero, model, glossy)
		SceneryParts.Blob("Tail", Vector3.new(1.3, 0.55, 0.55), TEAR, CFrame.new(-0.55, 0, 0), model, glossy)
		SceneryParts.Ball("Shine", 0.25, WHITE, Vector3.new(0.15, 0.2, 0.45), model)
		return drop
	end)
	model:SetAttribute("NoseAngle", 0)
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Tear" then
		return { build = teardrop, scale = TEAR_SCALE, spin = 0, trailColor = TEAR, emitters = false }
	end
	local ball = BALLS[variantOf(info.variant)]
	return { model = ball.model, spin = 0, trailColor = ball.color }
end

local function findBone(body: Model, name: string): Bone?
	local found = body:FindFirstChild(name, true)
	return if found and found:IsA("Bone") then found else nil
end

local function rig(body: Model): Bones
	local bones: Bones = {
		up = findBone(body, "UpMouth"),
		down = findBone(body, "DownMouth"),
		eye = findBone(body, "Eye"),
		upperLid = findBone(body, "UpperEyelid"),
		lowerLid = findBone(body, "LowerEyeLid"),
		head = findBone(body, "Head"),
		nod = {},
		roll = {},
	}
	local pivot = body:GetPivot()
	for _, bone in { bones.up, bones.down, bones.eye, bones.upperLid, bones.lowerLid, bones.head } do
		if bone then
			-- The rig came from Blender with every bone turned differently, so axes are carried into each bone's space.
			local rest = bone.WorldCFrame
			bones.nod[bone] = rest:VectorToObjectSpace(pivot.XVector)
			bones.roll[bone] = rest:VectorToObjectSpace(pivot.ZVector)
		end
	end
	return bones
end

-- `nod` tips the front of the bone down (positive) or up; `roll` turns it about the face-on axis.
local function pose(bones: Bones, bone: Bone?, nod: number, roll: number?)
	if not bone then
		return
	end
	local transform = CFrame.fromAxisAngle(bones.nod[bone], nod)
	if roll and roll ~= 0 then
		transform *= CFrame.fromAxisAngle(bones.roll[bone], roll)
	end
	bone.Transform = transform
end

local function blink(elapsed: number, every: number, offset: number): number
	local phase = (elapsed + offset) % every
	return if phase < BLINK_SECONDS then math.sin(phase / BLINK_SECONDS * math.pi) else 0
end

-- The face on each ball, played on its bones: small turns only, since the body is scaled and the rig is tiny.
local function expression(
	variant: number,
	info: FxKitTypes.ShellInfo,
	landings: { number }
): (bones: Bones, elapsed: number) -> ()
	local offset = FxArena.rng:NextNumber(0, 2)
	local phase, last = 0, 0
	if variant == RED then
		local bites = table.clone(landings)
		table.insert(bites, info.flight)
		local upcoming = 1
		return function(bones: Bones, elapsed: number)
			while upcoming < #bites and elapsed >= bites[upcoming] do
				upcoming += 1
			end
			local rush = math.clamp(1 - (bites[upcoming] - elapsed) / CHOMP_RUSH_SECONDS, 0, 1)
			phase += (elapsed - last) * (CHOMP_SLOW + (CHOMP_FAST - CHOMP_SLOW) * rush)
			last = elapsed
			local open = math.clamp(math.sin(phase) * 2, 0, 1) * CHOMP_OPEN
			pose(bones, bones.up, -open)
			pose(bones, bones.down, open)
		end
	elseif variant == YELLOW then
		return function(bones: Bones, elapsed: number)
			local beat = 0.5 + 0.5 * math.sin(elapsed * SMILE_SPEED)
			local shut = blink(elapsed, HAPPY_BLINK_EVERY, offset) * BLINK_ANGLE
			pose(bones, bones.up, -beat * SMILE_OPEN * 0.6)
			pose(bones, bones.down, beat * SMILE_OPEN)
			pose(bones, bones.eye, math.sin(elapsed * SMILE_SPEED + 1) * EYE_BOB)
			pose(bones, bones.upperLid, shut)
			pose(bones, bones.lowerLid, -shut * 0.5)
		end
	elseif variant == PINK then
		return function(bones: Bones, elapsed: number)
			local quiver = math.sin(elapsed * SOB_SPEED) * SOB_QUIVER
			local shut = math.max(SAD_DROOP, blink(elapsed, SAD_BLINK_EVERY, offset) * BLINK_ANGLE)
			pose(bones, bones.up, -SOB_OPEN * 0.5 + quiver * 0.5)
			pose(bones, bones.down, SOB_OPEN + quiver)
			pose(bones, bones.upperLid, shut)
			pose(bones, bones.lowerLid, -shut * 0.3)
		end
	end
	local rolling = info.kind == "Roll"
	return function(bones: Bones, elapsed: number)
		local shiver = math.sin(elapsed * ANGRY_SHIVER_SPEED) * ANGRY_SHIVER * (if rolling then 1.6 else 1)
		local grit = math.sin(elapsed * ANGRY_SHIVER_SPEED * 0.9) * ANGRY_GRIT
		pose(bones, bones.head, 0, shiver)
		pose(bones, bones.up, grit)
		pose(bones, bones.down, -grit)
		pose(bones, bones.upperLid, ANGRY_SQUINT)
		pose(bones, bones.lowerLid, -ANGRY_LOWER)
	end
end

-- Pops out of the barrel small, overshoots and settles, like PopShot's showOff.
local function popScale(elapsed: number): number
	if elapsed >= POP_SECONDS * 1.5 then
		return 1
	end
	local t = math.clamp(elapsed / POP_SECONDS, 0, 1.5)
	local grow = 1 - (1 - math.min(t, 1)) ^ 3 * (1 - POP_FROM)
	local wobble = math.sin(t * math.pi * 2) * (1 - math.min(t, 1)) * POP_STRETCH
	return grow * (1 + wobble)
end

-- The body: turned to the camera and rocking, scaled for the party pop and the landing squash, face animated.
local function body(
	info: FxKitTypes.ShellInfo,
	variant: number,
	popping: boolean,
	landings: { number },
	squashAt: ((elapsed: number) -> number)?
): FxKitTypes.Rider
	local angry = variant == BLUE
	local speed = if angry then ANGRY_WOBBLE_SPEED else WOBBLE_SPEED
	local degrees = if angry then ANGRY_WOBBLE_DEGREES else WOBBLE_DEGREES
	local first, last = info.samples[1], info.samples[#info.samples]
	local heading = if last and first and last[1] < first[1] then -1 else 1
	local lean = if angry and info.kind == "Roll" then -heading * CHARGE_LEAN else 0
	local animate = expression(variant, info, landings)
	local bones: Bones? = nil
	local baseScale: number? = nil
	local applied = 1
	return {
		Step = function(elapsed: number, position: Vector3, model: Model?)
			local camera = Workspace.CurrentCamera
			if not model or not camera then
				return
			end
			local rock = math.sin(elapsed * speed) * degrees
			if variant == PINK then
				rock += math.sin(elapsed * SOB_SPEED) * SOB_DEGREES
			end
			local away = camera.CFrame.LookVector
			local facing = CFrame.lookAt(position, position + away) * CFrame.Angles(0, 0, math.rad(rock) + lean)
			model:PivotTo(ArenaScale.OutFrame(facing))

			local base = baseScale or model:GetScale()
			baseScale = base
			local factor = (if popping then popScale(elapsed) else 1) * (1 - (if squashAt then squashAt(elapsed) else 0))
			if math.abs(factor - applied) > SCALE_EPSILON then
				applied = factor
				model:ScaleTo(base * factor)
			end

			local rigged = bones or rig(model)
			bones = rigged
			animate(rigged, elapsed)
		end,
	}
end

-- Sample times where the path stops falling and starts rising: the red hops and the yellow bounces.
local function landingTimes(samples: { { number } }): { number }
	local times = {}
	for index = 2, #samples - 1 do
		local y = samples[index][2]
		if y <= samples[index - 1][2] and y < samples[index + 1][2] then
			table.insert(times, (index - 1) * Ballistics.SampleSeconds)
		end
	end
	return times
end

-- A puff of dust on every ground touch; the squash is read by the body. The cue is the touch's own blast.
local function touchdowns(times: { number }): (FxKitTypes.Rider, (elapsed: number) -> number)
	local touched = 0
	local rider: FxKitTypes.Rider = {
		Step = function(elapsed: number, position: Vector3)
			while touched < #times and elapsed >= times[touched + 1] do
				touched += 1
				FxKitArt.Puff(position - Vector3.new(0, 0.6, 0), 4, DUST, 0.6)
			end
		end,
	}
	local function squashAt(elapsed: number): number
		local since = if touched > 0 then elapsed - times[touched] else math.huge
		return if since < SQUASH_SECONDS then SQUASH * (1 - since / SQUASH_SECONDS) else 0
	end
	return rider, squashAt
end

-- The crybaby's sobbing, flicked off both cheeks: tiny and short-lived, unlike the real tears it drops.
local function sniffle(position: Vector3)
	local rng = FxArena.rng
	for _, side in { -1, 1 } do
		FxBits.Spawn({
			position = position + Vector3.new(side * 0.6, 0.3, FxDraw.FrontZ * 0.5),
			velocity = Vector3.new(side * SNIFFLE_FLING * rng:NextNumber(0.6, 1.2), rng:NextNumber(1, 3), 0),
			size = Vector3.one * SNIFFLE_SIZE,
			color = FxArena.Pick(WATER),
			life = SNIFFLE_LIFE,
			gravity = 20,
			neon = false,
			grounded = false,
		})
	end
end

local function steam(position: Vector3)
	FxKitArt.Puff(position + Vector3.new(0, 1, 0), 2, STEAM, 0.35)
end

-- On the ground the angry ball kicks up dust and rumbles along.
local function charge(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local landed = false
	local dust = FxKitArt.Every(DUST_EVERY, function(position: Vector3)
		FxKitArt.Puff(position - Vector3.new(0, 0.8, 0), 3, DUST, 0.5)
	end)
	local rumble = FxKitArt.Every(RUMBLE_EVERY, function(position: Vector3)
		FxSound.Cue(info.weaponId, "Charge", position, FxArena.rng:NextNumber(0.9, 1.15))
	end)
	local land: FxKitTypes.Rider = {
		Step = function(_elapsed: number, position: Vector3)
			if not landed then
				landed = true
				FxSound.Cue(info.weaponId, "Land", position)
			end
		end,
	}
	return FxKitArt.Combine(land, FxKitArt.Combine(dust, rumble)) :: FxKitTypes.Rider
end

local function confetti(position: Vector3)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(CONFETTI_BITS) do
		local theta = rng:NextNumber(0.15, 0.85) * math.pi
		local long = rng:NextNumber(0.35, 0.6)
		FxBits.Spawn({
			position = position,
			velocity = Vector3.new(math.cos(theta), math.sin(theta), 0) * CONFETTI_SPEED * rng:NextNumber(0.5, 1.2),
			size = Vector3.new(long, long * 0.45, 0.08),
			color = FxArena.Pick(CONFETTI),
			life = CONFETTI_LIFE * rng:NextNumber(0.7, 1.2),
			gravity = 18,
			neon = false,
			grounded = true,
		})
	end
end

-- The party pack bursting open at the barrel, once per volley however many balls fly out of it.
local function burst(info: FxKitTypes.ShellInfo, position: Vector3)
	local now = os.clock()
	local previous = volleyAt[info.userId]
	if previous and now - previous < VOLLEY_WINDOW then
		return
	end
	for userId, at in volleyAt do
		if now - at > VOLLEY_WINDOW then
			volleyAt[userId] = nil
		end
	end
	volleyAt[info.userId] = now
	confetti(position)
	FxKitArt.Stars(position, PARTY_STARS, CONFETTI, 0.55, PARTY_STAR_REACH, STAR_SECONDS)
	FxKitArt.Puff(position, 6, WHITE, 0.5)
	FxSound.Cue(info.weaponId, "Party", position)
	FxSound.Cue(info.weaponId, "Confetti", position, FxArena.rng:NextNumber(0.95, 1.1))
	FxCamera.Shake(PARTY_SHAKE)
end

-- Each party ball's way out of the bag: the burst (first ball only), a puff of its colour and a short streak.
local function launch(info: FxKitTypes.ShellInfo, ball: Ball): FxKitTypes.Rider
	local streak = FxKitArt.Streak({ color = ball.color, width = POP_STREAK_WIDTH, lifetime = POP_STREAK_SECONDS })
	local streakStep, streakFinish = streak.Step, streak.Finish
	local started, done = false, false
	local function stop(position: Vector3)
		done = true
		if streakFinish then
			streakFinish(position)
		end
	end
	return {
		Step = function(elapsed: number, position: Vector3, model: Model?)
			if not started then
				started = true
				burst(info, position)
				FxKitArt.Puff(position, 2, ball.color, 0.35)
			end
			if done then
				return
			end
			if elapsed > POP_STREAK_SECONDS then
				stop(position)
			elseif streakStep then
				streakStep(elapsed, position, model)
			end
		end,
		Finish = function(position: Vector3)
			if not done then
				stop(position)
			end
		end,
	}
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Tear" then
		return nil
	end
	local variant = variantOf(info.variant)
	local popping = isParty(info) and info.kind ~= "Roll"
	local landings = landingTimes(info.samples)
	local extra: FxKitTypes.Rider? = nil
	local squashAt: ((elapsed: number) -> number)? = nil
	if variant == RED or variant == YELLOW then
		local touch, squash = touchdowns(landings)
		squashAt = squash
		local sparks = if variant == RED
			then FxKitArt.Sparks(GLINTS, GLINT_EVERY, GLINT_SPEED, GLINT_SIZE)
			else FxKitArt.Sparks(HAPPY, HAPPY_EVERY, GLINT_SPEED, GLINT_SIZE)
		extra = FxKitArt.Combine(touch, sparks)
	elseif variant == PINK then
		extra = FxKitArt.Every(SNIFFLE_EVERY, sniffle)
	elseif info.kind == "Roll" then
		extra = FxKitArt.Combine(charge(info), FxKitArt.Every(STEAM_EVERY, steam))
	else
		extra = FxKitArt.Every(STEAM_EVERY, steam)
	end
	if popping then
		extra = FxKitArt.Combine(launch(info, BALLS[variant]), extra)
	end
	return FxKitArt.Combine(body(info, variant, popping, landings, squashAt), extra)
end

local function splash(center: Vector3, colors: { Color3 }, share: number)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(math.ceil(SPLASH_BITS * share)) do
		local theta = rng:NextNumber(0.1, 0.9) * math.pi
		FxBits.Spawn({
			position = center,
			velocity = Vector3.new(math.cos(theta), math.sin(theta), 0) * SPLASH_SPEED * rng:NextNumber(0.6, 1.2),
			size = Vector3.one * SPLASH_SIZE * rng:NextNumber(0.7, 1.3),
			color = FxArena.Pick(colors),
			life = SPLASH_LIFE,
			gravity = 30,
			neon = false,
			grounded = true,
		})
	end
end

-- A flat round piece facing the camera that pops to `full`, drifts up `rise` studs and fades.
local function flat(name: string, full: Vector3, color: Color3, at: Vector3, seconds: number, rise: number)
	local piece = FxKitArt.Piece(name, full * 0.2, color, CFrame.new(at), seconds)
	if not piece then
		return
	end
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = piece
	FxArena.Tween(piece, seconds * 0.25, { Size = full }, Enum.EasingStyle.Back)
	if rise ~= 0 then
		FxArena.Tween(piece, seconds, { CFrame = CFrame.new(at + Vector3.new(0, rise, 0)) })
	end
	FxArena.Tween(piece, seconds * 0.5, { Transparency = 1 }, nil, nil, seconds * 0.5)
end

local function smiley(center: Vector3, size: number)
	local front = Vector3.new(0, 0, 0.15)
	flat("Smiley", Vector3.new(size, size, THIN), SMILEY, center, SMILE_SECONDS, SMILE_RISE)
	for _, side in { -1, 1 } do
		local eye = center + Vector3.new(side * size * 0.18, size * 0.12, 0) + front
		flat("Eye", Vector3.new(size * 0.12, size * 0.18, THIN), INK, eye, SMILE_SECONDS, SMILE_RISE)
	end
	for index = 1, SMILE_DOTS do
		local theta = math.rad(200 + 140 * (index - 1) / (SMILE_DOTS - 1))
		local dot = center + Vector3.new(math.cos(theta), math.sin(theta), 0) * size * 0.28 + front
		flat("Smile", Vector3.one * size * 0.09, INK, dot, SMILE_SECONDS, SMILE_RISE)
	end
end

local function fxOf(data: FxKitTypes.BlastData): { [string]: any }
	return if type(data.fx) == "table" then data.fx else {}
end

-- One jaw of the chomp: a gum bar lined with diamond teeth, snapping from `open` studs above (or below) to shut.
local function jaw(center: Vector3, width: number, side: number, open: number)
	local rng = FxArena.rng
	local shut = side * width * 0.12
	local delta = Vector3.new(0, shut - side * open, 0)
	local pieces: { { part: Part, from: Vector3 } } = {}
	local gumAt = center + Vector3.new(0, side * (open + width * 0.12), 0)
	local gum = FxKitArt.Piece("Gum", Vector3.new(width, width * 0.16, THIN), GUM, CFrame.new(gumAt), JAW_SECONDS)
	if gum then
		table.insert(pieces, { part = gum, from = gumAt })
	end
	local teeth = math.max(2, FxArena.Count(JAW_TEETH))
	local tooth = width / teeth * 0.75
	for index = 1, teeth do
		local x = (index - (teeth + 1) / 2) * width / teeth + rng:NextNumber(-0.05, 0.05)
		local at = center + Vector3.new(x, side * open, 0.1)
		local cframe = CFrame.new(at) * CFrame.Angles(0, 0, math.pi / 4)
		local part = FxKitArt.Piece("Tooth", Vector3.new(tooth, tooth, THIN), TEETH, cframe, JAW_SECONDS)
		if part then
			table.insert(pieces, { part = part, from = at })
		end
	end
	for _, piece in pieces do
		local to = CFrame.new(piece.from + delta) * piece.part.CFrame.Rotation
		FxArena.Tween(piece.part, JAW_SECONDS * 0.3, { CFrame = to }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		FxArena.Tween(piece.part, JAW_SECONDS * 0.4, { Transparency = 1 }, nil, nil, JAW_SECONDS * 0.6)
	end
end

local function chomp(data: FxKitTypes.BlastData, center: Vector3, radius: number, share: number)
	local fx = fxOf(data)
	local bite = fx.bite == true
	local number = FxDraw.Number(fx.chomp) or 1
	local size = if bite then BITE_SCALE else 1
	local width = radius * 0.9 * size
	jaw(center, width, 1, width * 0.45)
	jaw(center, width, -1, width * 0.45)
	FxSound.Cue(data.weaponId, "Snap", center, 1 + (number - 1) * BITE_PITCH_STEP)
	FxDraw.Later(JAW_SECONDS * 0.3, function()
		local stars = math.ceil((if bite then 8 else 5) * share)
		FxKitArt.Stars(center, stars, BALLS[RED].splash, radius * 0.22 * size, radius * size, STAR_SECONDS)
		FxKitArt.Puff(center, math.ceil((if bite then 8 else 5) * share), WHITE, radius / 10 * size)
		if bite then
			FxSound.Cue(data.weaponId, "Bite", center)
		end
	end)
end

local function happy(data: FxKitTypes.BlastData, x: number, y: number, radius: number, share: number)
	local fx = fxOf(data)
	local center = FxDraw.At(x, y)
	local smile = FxDraw.Number(fx.smile)
	if smile then
		smiley(FxDraw.At(x, y + radius * 0.6), radius * 0.8)
		FxKitArt.Stars(center, math.ceil(3 * share), HAPPY, radius * 0.15, radius * 0.8, STAR_SECONDS)
		FxSound.Cue(data.weaponId, "Bounce", center, 1 + (smile - 1) * BOUNCE_PITCH_STEP)
		return
	end
	local bounces = FxDraw.Number(fx.bounces) or 0
	local stars = math.ceil((7 + bounces * 2) * share)
	FxKitArt.Stars(FxDraw.At(x, y + radius * 0.3), stars, HAPPY, radius * 0.2, radius, STAR_SECONDS)
	FxSound.Cue(data.weaponId, "Cheer", center)
end

local function crying(data: FxKitTypes.BlastData, x: number, y: number, radius: number, share: number)
	local center = FxDraw.At(x, y)
	local puddle = Vector3.new(radius * 1.2, radius * 0.45, 1)
	if fxOf(data).tear ~= nil then
		flat("Puddle", puddle * TEAR_PUDDLE, TEAR, center, PUDDLE_SECONDS * 0.6, 0)
		FxDraw.Spray(center, math.ceil(4 * share), WATER, radius * 2, false, 0.6)
		FxSound.Cue(data.weaponId, "Drip", center, FxArena.rng:NextNumber(0.9, 1.2))
		return
	end
	flat("Puddle", puddle, TEAR, center, PUDDLE_SECONDS, 0)
	FxDraw.Ring(x, y, radius * 0.3, radius * 1.2, RING_SECONDS, TEAR)
	FxDraw.Spray(center, math.ceil(14 * share), WATER, radius * 2.5, false, 0.9)
	FxSound.Cue(data.weaponId, "Splat", center, FxArena.rng:NextNumber(0.9, 1.15))
	FxSound.Cue(data.weaponId, "Pop", center, FxArena.rng:NextNumber(0.9, 1.2))
end

local function ram(data: FxKitTypes.BlastData, x: number, y: number, radius: number, share: number)
	local center = FxDraw.At(x, y)
	FxDraw.Ring(x, y, radius * 0.2, radius * 1.8, RAM_RING_SECONDS, WHITE)
	FxKitArt.Puff(center, math.ceil(8 * share), DUST, radius / 8)
	FxKitArt.Stars(center, math.ceil(6 * share), IMPACT, radius * 0.2, radius * 1.2, STAR_SECONDS)
	FxSound.Cue(data.weaponId, "Ram", center)
	FxCamera.Shake(RAM_SHAKE * share)
end

local function angry(data: FxKitTypes.BlastData, x: number, y: number, radius: number, share: number)
	local fx = fxOf(data)
	local center = FxDraw.At(x, y)
	local charged = math.clamp(FxDraw.Number(fx.charge) or 0, 0, 1)
	local rage = 1 + charged
	FxDraw.Ring(x, y, radius * 0.3, radius * 1.1, RING_SECONDS, BALLS[BLUE].splash[2])
	if charged > 0 then
		FxDraw.Ring(x, y, radius * 0.2, radius * (0.8 + 0.6 * charged), RING_SECONDS * 1.3, RAGE)
	end
	FxDraw.Spray(center, math.ceil(12 * share * rage), ROCKS, radius * 2.5, false, 1.1)
	FxKitArt.Smoke(center, math.ceil(6 * share * rage), DARK_SMOKE, radius / 12)
	FxSound.Cue(data.weaponId, "Thump", center)
	FxSound.Cue(data.weaponId, "Clang", center)
	if fx.rammed == true then
		ram(data, x, y, radius, share)
	end
end

-- The little touches (a tear landing, a smiley pop) are drawn by the kit alone, not as fireballs.
function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	local fx = fxOf(data)
	return fx.tear ~= nil or fx.smile ~= nil
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = fxOf(data)
	local variant = variantOf(fx.variant)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	-- Party volley blasts land close together, so each is drawn lighter.
	local share = if fx.volley == true then PARTY_SHARE else 1
	local small = fx.tear ~= nil or fx.smile ~= nil
	splash(FxArena.World(x, y, 0), BALLS[variant].splash, if small then share * SMALL_SHARE else share)
	if variant == RED then
		chomp(data, FxDraw.At(x, y + radius * 0.3), radius, share)
	elseif variant == YELLOW then
		happy(data, x, y, radius, share)
	elseif variant == PINK then
		crying(data, x, y, radius, share)
	else
		angry(data, x, y, radius, share)
	end
end

return Kit
