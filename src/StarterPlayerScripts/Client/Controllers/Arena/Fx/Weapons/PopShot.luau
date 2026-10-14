--!strict
local RunService = game:GetService("RunService")

local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local FxKitArt = require("../FxKitArt")
local FxSound = require("../FxSound")

local GOLD = Color3.fromRGB(255, 214, 80)
local SPARKS = { GOLD, Color3.fromRGB(255, 240, 150), Color3.fromRGB(255, 170, 40) }
local STARS = { Color3.fromRGB(255, 222, 60), Color3.fromRGB(255, 236, 110), Color3.fromRGB(255, 196, 70) }
local CLOUD = { Color3.fromRGB(255, 246, 228), Color3.fromRGB(240, 226, 206), Color3.fromRGB(255, 236, 214) }
local BROWN_SMOKE = Color3.fromRGB(120, 86, 58)
local THIN = 0.3
local SPARK_EVERY = 0.04
local SPARK_SPEED = 4
local SPARK_SIZE = 0.35
local TWINKLE_LIFE = 0.22
local GLINT_LIFE = 0.5
local POP_SECONDS = 0.22
local POP_STRETCH = 0.35
local FLIP_SECONDS = 0.38
local FLIP_MARGIN = 0.3
local STAR_COUNT = 6
local STAR_SECONDS = 0.7
local CLOUD_PUFFS = 7
local CLOUD_SECONDS = 0.75
local DIZZY_STARS = 3
local DIZZY_SECONDS = 1.3
local DIZZY_SPIN = 7
local DIZZY_WIDTH = 0.9
local DIZZY_HEIGHT = 0.3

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

local function apexTime(samples: { { number } }): number
	local best, bestY = 1, -math.huge
	for index, sample in samples do
		if sample[2] > bestY then
			best, bestY = index, sample[2]
		end
	end
	return (best - 1) * Ballistics.SampleSeconds
end

-- A golden glint now and then, with a brief bright twinkle; the steady trail stays matte so it never reads as neon.
local function sparkle(): FxKitTypes.Rider
	local nextAt, count = 0, 0
	return {
		Step = function(elapsed: number, position: Vector3)
			if elapsed < nextAt then
				return
			end
			nextAt = elapsed + SPARK_EVERY
			count += 1
			local rng = FxArena.rng
			local twinkle = count % 3 == 0
			FxBits.Spawn({
				position = position,
				velocity = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), 0) * SPARK_SPEED,
				size = Vector3.one * SPARK_SIZE * rng:NextNumber(0.7, 1.2),
				color = FxArena.Pick(SPARKS),
				life = if twinkle then TWINKLE_LIFE else GLINT_LIFE,
				gravity = 10,
				neon = twinkle,
				grounded = false,
			})
		end,
	}
end

-- Pops out of the barrel stretched long, and shows off with one cartwheel at the top of its arc.
local function showOff(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local apex = apexTime(info.samples)
	local flips = apex > FLIP_SECONDS and apex < info.flight - FLIP_MARGIN
	local flipStart = apex - FLIP_SECONDS / 2
	local direction = if info.samples[#info.samples][1] >= info.samples[1][1] then -1 else 1
	local scale: number? = nil
	local twirled = false
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if flips and not twirled and elapsed >= flipStart then
				twirled = true
				FxSound.Cue(info.weaponId, "Twirl", position)
			end
			if not body then
				return
			end
			if elapsed < POP_SECONDS * 1.5 then
				scale = scale or body:GetScale()
				local t = math.clamp(elapsed / POP_SECONDS, 0, 1.5)
				local wobble = math.sin(t * math.pi * 2) * (1 - math.min(t, 1)) * POP_STRETCH
				body:ScaleTo((scale :: number) * (1 + wobble))
			end
			if flips and elapsed >= flipStart and elapsed <= flipStart + FLIP_SECONDS then
				local t = (elapsed - flipStart) / FLIP_SECONDS
				local eased = t * t * (3 - 2 * t)
				body:PivotTo(body:GetPivot() * CFrame.Angles(0, 0, direction * eased * math.pi * 2))
			end
		end,
	}
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	return FxKitArt.Combine(sparkle(), showOff(info))
end

local function starPieces(center: CFrame, size: number, color: Color3, seconds: number): { Part }
	local pieces = {}
	for _, turn in { 0, math.pi / 4 } do
		local cframe = center * CFrame.Angles(0, 0, turn)
		local piece = FxKitArt.Piece("Star", Vector3.new(size, size, THIN), color, cframe, seconds)
		if piece then
			table.insert(pieces, piece)
		end
	end
	return pieces
end

local function flingStars(center: Vector3, radius: number)
	local rng = FxArena.rng
	local shown = FxArena.Count(STAR_COUNT)
	for index = 1, shown do
		local theta = math.pi * (0.1 + 0.8 * (index - 0.5) / shown) + rng:NextNumber(-0.2, 0.2)
		local target = center + Vector3.new(math.cos(theta), math.sin(theta), 0) * radius * rng:NextNumber(0.9, 1.3)
		local spin = rng:NextNumber(-4, 4)
		local size = radius * rng:NextNumber(0.16, 0.24)
		for offset, piece in starPieces(CFrame.new(center), size, FxArena.Pick(STARS), STAR_SECONDS) do
			local goal = {
				CFrame = CFrame.new(target) * CFrame.Angles(0, 0, spin + offset * math.pi / 4),
				Size = Vector3.new(size, size, THIN) * 0.4,
				Transparency = 1,
			}
			FxArena.Tween(piece, STAR_SECONDS, goal, Enum.EasingStyle.Quart)
		end
	end
end

-- The cartoon "POOF": round cloud lumps balloon out from the blast and sag away.
local function poof(center: Vector3, radius: number)
	local rng = FxArena.rng
	local shown = FxArena.Count(CLOUD_PUFFS)
	for index = 1, shown do
		local theta = math.pi * 2 * index / shown + rng:NextNumber(-0.25, 0.25)
		local spot = center + Vector3.new(math.cos(theta), math.sin(theta) * 0.6, 0) * radius * 0.55
		local full = Vector3.new(1, 0.85, 0.6) * radius * rng:NextNumber(0.45, 0.65)
		local lump = FxKitArt.Piece("Poof", full * 0.2, FxArena.Pick(CLOUD), CFrame.new(center), CLOUD_SECONDS)
		if lump then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = lump
			FxArena.Tween(lump, CLOUD_SECONDS * 0.3, { Size = full, Position = spot }, Enum.EasingStyle.Back)
			local sag = { Size = full * 0.5, Transparency = 1, Position = spot + Vector3.new(0, radius * 0.2, 0) }
			FxArena.Tween(lump, CLOUD_SECONDS * 0.6, sag, nil, Enum.EasingDirection.In, CLOUD_SECONDS * 0.4)
		end
	end
end

-- The after-beat: a ring of little stars circling over the crater, like a cartoon bonk.
local function dizzy(center: Vector3, radius: number)
	local rings = {}
	for index = 1, DIZZY_STARS do
		table.insert(rings, starPieces(CFrame.new(center), radius * 0.13, STARS[index], FxArena.Real(DIZZY_SECONDS)))
	end
	local width, height = radius * DIZZY_WIDTH, radius * DIZZY_HEIGHT
	animate(DIZZY_SECONDS, function(t: number): boolean
		local fade = math.max(0, (t - 0.6) / 0.4)
		for index, pieces in rings do
			local theta = t * DIZZY_SPIN + math.pi * 2 * index / DIZZY_STARS
			local spot = center + Vector3.new(math.cos(theta) * width, math.sin(theta) * height, math.sin(theta))
			for offset, piece in pieces do
				if not piece.Parent then
					return false
				end
				piece.CFrame = ArenaScale.OutFrame(CFrame.new(spot) * CFrame.Angles(0, 0, t * 6 + offset * math.pi / 4))
				piece.Transparency = fade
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
	local center = FxDraw.At(x, y + radius * 0.3)
	poof(FxDraw.At(x, y + radius * 0.15), radius)
	flingStars(center, radius)
	FxSound.Cue(data.weaponId, "Stars", center)
	FxKitArt.Smoke(FxDraw.At(x, y), 6, BROWN_SMOKE, radius / 12)
	FxDraw.Later(STAR_SECONDS * 0.6, function()
		dizzy(FxDraw.At(x, y + radius * 0.75), radius)
	end)
end

return Kit
