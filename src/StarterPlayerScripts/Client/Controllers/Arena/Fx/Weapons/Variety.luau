--!strict
local Workspace = game:GetService("Workspace")

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")

type Ball = { model: string, color: Color3, splash: { Color3 } }

-- The server's `variant`: 1 red (grinning chomper), 2 yellow (happy bouncer), 3 pink (crying, bursts in tears),
-- 4 blue (angry charger). Each authored model in Assets/WeaponModels has its face on +Z.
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
local WHITE = Color3.new(1, 1, 1)
local TEETH = Color3.fromRGB(255, 252, 240)
local GUM = Color3.fromRGB(200, 30, 50)
local GLINTS = { WHITE, Color3.fromRGB(255, 200, 200), Color3.fromRGB(255, 90, 80) }
local HAPPY = { Color3.fromRGB(255, 236, 110), Color3.fromRGB(255, 250, 190), Color3.fromRGB(255, 200, 60) }
local TEAR = Color3.fromRGB(150, 210, 255)
local WATER = { TEAR, Color3.fromRGB(200, 236, 255), Color3.fromRGB(110, 180, 245) }
local STEAM = Color3.fromRGB(235, 240, 250)
local DUST = Color3.fromRGB(190, 160, 120)
local ROCKS = { Color3.fromRGB(120, 100, 80), Color3.fromRGB(90, 76, 62), Color3.fromRGB(150, 130, 105) }
local DARK_SMOKE = Color3.fromRGB(60, 66, 90)
local WOBBLE_DEGREES = 12
local WOBBLE_SPEED = 9
local ANGRY_WOBBLE_SPEED = 22
local ANGRY_WOBBLE_DEGREES = 6
local CHARGE_LEAN = 0.3
local SPLASH_BITS = 12
local SPLASH_SPEED = 14
local SPLASH_SIZE = 0.45
local SPLASH_LIFE = 0.7
local GLINT_EVERY = 0.07
local GLINT_SPEED = 3
local GLINT_SIZE = 0.3
local JAW_SECONDS = 0.5
local JAW_TEETH = 4
local THIN = 0.3
local BITE_SCALE = 1.5
local STAR_SECONDS = 0.6
local SQUASH_SECONDS = 0.16
local SQUASH = 0.35
local BOUNCE_PITCH_STEP = 0.15
local HAPPY_EVERY = 0.05
local TEAR_EVERY = 0.08
local TEAR_SIZE = 0.35
local TEAR_FALL = 3.5
local TEAR_SECONDS = 0.5
local PUDDLE_SECONDS = 1
local STEAM_EVERY = 0.14
local DUST_EVERY = 0.09
local RUMBLE_EVERY = 0.5
local RING_SECONDS = 0.4

local Kit: FxKitTypes.Kit = {}

local function variantOf(variant: any): number
	return if type(variant) == "number" and BALLS[variant] then variant else RED
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	local ball = BALLS[variantOf(info.variant)]
	return { model = ball.model, spin = 0, trailColor = ball.color }
end

-- The face always turns to the camera, rocking as it flies; the angry one shakes fast and leans into its charge.
local function face(info: FxKitTypes.ShellInfo, angry: boolean): FxKitTypes.Rider
	local speed = if angry then ANGRY_WOBBLE_SPEED else WOBBLE_SPEED
	local degrees = if angry then ANGRY_WOBBLE_DEGREES else WOBBLE_DEGREES
	local first, last = info.samples[1], info.samples[#info.samples]
	local heading = if last and first and last[1] < first[1] then -1 else 1
	local lean = if angry and info.kind == "Roll" then -heading * CHARGE_LEAN else 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			local camera = Workspace.CurrentCamera
			if not body or not camera then
				return
			end
			local away = camera.CFrame.LookVector
			local rock = math.rad(math.sin(elapsed * speed) * degrees) + lean
			local facing = CFrame.lookAt(position, position + away) * CFrame.Angles(0, 0, rock)
			body:PivotTo(ArenaScale.OutFrame(facing))
		end,
	}
end

-- Sample times where the path stops falling and starts rising: the ground touches.
local function bounceTimes(samples: { { number } }): { number }
	local times = {}
	for index = 2, #samples - 1 do
		local y = samples[index][2]
		if y <= samples[index - 1][2] and y < samples[index + 1][2] then
			table.insert(times, (index - 1) * Ballistics.SampleSeconds)
		end
	end
	return times
end

-- A squash on every ground touch, a boing rising in pitch, and a puff of dust.
local function bouncy(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local times = bounceTimes(info.samples)
	local touched = 0
	local baseScale: number? = nil
	local squashed = 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			while touched < #times and elapsed >= times[touched + 1] do
				touched += 1
				FxSound.Cue(info.weaponId, "Bounce", position, 1 + (touched - 1) * BOUNCE_PITCH_STEP)
				FxKitArt.Puff(position, 4, DUST, 0.6)
				FxKitArt.Stars(position, 3, HAPPY, 0.6, 3, STAR_SECONDS)
			end
			if not body then
				return
			end
			baseScale = baseScale or body:GetScale()
			local since = if touched > 0 then elapsed - times[touched] else math.huge
			local squash = if since < SQUASH_SECONDS then SQUASH * (1 - since / SQUASH_SECONDS) else 0
			if squash ~= squashed then
				squashed = squash
				body:ScaleTo((baseScale :: number) * (1 - squash))
			end
		end,
	}
end

local function tear(position: Vector3)
	local rng = FxArena.rng
	local spot = position + Vector3.new(rng:NextNumber(-0.5, 0.5), 0, FxDraw.FrontZ * 0.5)
	local look = { shape = Enum.PartType.Ball }
	local drop = FxKitArt.Piece("Tear", Vector3.one * TEAR_SIZE, TEAR, CFrame.new(spot), TEAR_SECONDS + 0.1, look)
	if drop then
		local goal = { Position = spot - Vector3.new(0, TEAR_FALL, 0), Size = Vector3.new(0.6, 1.4, 0.6) * TEAR_SIZE }
		FxArena.Tween(drop, TEAR_SECONDS, goal, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		FxArena.Tween(drop, TEAR_SECONDS * 0.4, { Transparency = 1 }, nil, nil, TEAR_SECONDS * 0.6)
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

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local variant = variantOf(info.variant)
	local extra: FxKitTypes.Rider? = nil
	if variant == RED then
		extra = FxKitArt.Sparks(GLINTS, GLINT_EVERY, GLINT_SPEED, GLINT_SIZE)
	elseif variant == YELLOW then
		extra = FxKitArt.Combine(bouncy(info), FxKitArt.Sparks(HAPPY, HAPPY_EVERY, GLINT_SPEED, GLINT_SIZE))
	elseif variant == PINK then
		extra = FxKitArt.Every(TEAR_EVERY, tear)
	elseif info.kind == "Roll" then
		extra = charge(info)
	else
		extra = FxKitArt.Every(STEAM_EVERY, steam)
	end
	return FxKitArt.Combine(face(info, variant == BLUE), extra)
end

local function splash(center: Vector3, colors: { Color3 })
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(SPLASH_BITS) do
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

-- The server marks the red ball's direct tank hit (fx.bite).
local function bitTank(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.bite == true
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

local function chomp(data: FxKitTypes.BlastData, center: Vector3, radius: number)
	local bite = bitTank(data)
	local size = if bite then BITE_SCALE else 1
	local width = radius * 0.9 * size
	jaw(center, width, 1, width * 0.45)
	jaw(center, width, -1, width * 0.45)
	FxSound.Cue(data.weaponId, "Snap", center)
	FxDraw.Later(JAW_SECONDS * 0.3, function()
		FxKitArt.Stars(center, if bite then 8 else 5, BALLS[RED].splash, radius * 0.22 * size, radius * size, STAR_SECONDS)
		FxKitArt.Puff(center, if bite then 8 else 5, WHITE, radius / 10 * size)
		if bite then
			FxSound.Cue(data.weaponId, "Bite", center)
		end
	end)
end

local function puddle(center: Vector3, radius: number)
	local full = Vector3.new(radius * 1.2, radius * 0.45, 1)
	local piece = FxKitArt.Piece("Puddle", full * 0.2, TEAR, CFrame.new(center), PUDDLE_SECONDS)
	if not piece then
		return
	end
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = piece
	FxArena.Tween(piece, PUDDLE_SECONDS * 0.2, { Size = full }, Enum.EasingStyle.Back)
	FxArena.Tween(piece, PUDDLE_SECONDS * 0.5, { Transparency = 1 }, nil, nil, PUDDLE_SECONDS * 0.5)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = data.fx
	local variant = variantOf(if type(fx) == "table" then fx.variant else nil)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	splash(FxArena.World(x, y, 0), BALLS[variant].splash)
	if variant == RED then
		chomp(data, FxDraw.At(x, y + radius * 0.3), radius)
	elseif variant == YELLOW then
		FxKitArt.Stars(FxDraw.At(x, y + radius * 0.3), 7, HAPPY, radius * 0.2, radius, STAR_SECONDS)
		FxSound.Cue(data.weaponId, "Cheer", center)
	elseif variant == PINK then
		puddle(center, radius)
		FxDraw.Spray(center, 10, WATER, radius * 2.5, false, 0.9)
		FxSound.Cue(data.weaponId, "Splat", center, FxArena.rng:NextNumber(0.9, 1.15))
		FxSound.Cue(data.weaponId, "Pop", center, FxArena.rng:NextNumber(0.9, 1.2))
	else
		FxDraw.Ring(x, y, radius * 0.3, radius * 1.1, RING_SECONDS, BALLS[BLUE].splash[2])
		FxDraw.Spray(center, 12, ROCKS, radius * 2.5, false, 1.1)
		FxKitArt.Smoke(center, 6, DARK_SMOKE, radius / 12)
		FxSound.Cue(data.weaponId, "Thump", center)
		FxSound.Cue(data.weaponId, "Clang", center)
	end
end

return Kit
