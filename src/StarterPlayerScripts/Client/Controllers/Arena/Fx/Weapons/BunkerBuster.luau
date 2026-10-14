--!strict
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxCamera = require("../FxCamera")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local FxVfx = require("../FxVfx")

local WEAPON_ID = "BunkerBuster"
local HOT = Color3.fromRGB(255, 220, 140)
local ORANGE = Color3.fromRGB(255, 120, 30)
local DIRT = { Color3.fromRGB(122, 84, 52), Color3.fromRGB(150, 110, 70), Color3.fromRGB(96, 66, 42) }
local ROCKS = { Color3.fromRGB(70, 70, 76), Color3.fromRGB(96, 92, 90), Color3.fromRGB(122, 84, 52) }
local SPARKS = { HOT, ORANGE }
local DUST = Color3.fromRGB(150, 118, 84)
local CRACK = Color3.fromRGB(40, 26, 18)
local DRILL_SPIN = 18
local GRIND_SPIN = 40
local FLAME_EVERY = 0.03
local FLAME_SIZE = 1.4
local FLAME_SECONDS = 0.25
local GRIND_EVERY = 0.05
local GRIND_JITTER = 0.15
-- The grind builds: the shake and the spray grow from GRIND_START of full to full as the punch gets closer.
local GRIND_SHAKE = 0.9
local GRIND_START = 0.3
-- The hold model would otherwise draw at the resting kind's bigger scale.
local HOLD_SCALE = 0.75
local ZOOM_LEAD = 0.5
local ZOOM_WIDTH = 70
local ZOOM_HOLD = 1
local RELEASE_WIDTH = 120
local RELEASE_SECONDS = 1.1
-- While the charge grinds, cracks spread out through the ground from the hole and its rim heats up; the eruption
-- blows out along them.
local CRACKS = 6
local CRACK_WIDTH = 0.35
local CRACK_LENGTH = 10
local CRACK_FLASH = 0.25
local RIM_SIZE = 3
local GRIND_PITCH = 1.3
local PILLAR_WIDTH = 0.45
local PILLAR_HEIGHT = 2.4
local PILLAR_SECONDS = 0.7
local RAIN_DELAY = 0.55
local RAIN_ROCKS = 14
local RAIN_HEIGHT = 30
local RAIN_SPREAD = 1.4
local SPARK_LIFE = 0.3

local Kit: FxKitTypes.Kit = {}

-- The direction each shooter's drill last flew, so the charge waiting in the hole keeps pointing the same way.
local headings: { [number]: number } = {}
local scars: { [number]: { Part } } = {}

local function flame(position: Vector3)
	local piece = FxKitArt.Piece("BusterFlame", Vector3.one * FLAME_SIZE, ORANGE, CFrame.new(position), FLAME_SECONDS, {
		material = Enum.Material.SmoothPlastic,
		transparency = 0.25,
		shape = Enum.PartType.Ball,
	})
	if piece then
		FxArena.Tween(piece, FLAME_SECONDS, { Size = Vector3.one * FLAME_SIZE * 2, Transparency = 1 })
	end
end

local function spin(body: Model, turn: number)
	body:PivotTo(body:GetPivot() * CFrame.Angles(turn, 0, 0))
end

local function flying(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local last = info.samples[#info.samples]
	local landing = FxArena.World(last[1], last[2], 0)
	local previous: Vector3? = nil
	local nextFlame = 0
	local zoomed = info.variant == 2
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if previous and (position - previous).Magnitude > 1e-3 then
				local heading = position - previous
				headings[info.userId] = math.atan2(heading.Y, heading.X)
			end
			previous = position
			if body then
				spin(body, elapsed * DRILL_SPIN)
			end
			if elapsed >= nextFlame then
				nextFlame = elapsed + FLAME_EVERY
				flame(position)
			end
			if not zoomed and info.flight - elapsed <= ZOOM_LEAD then
				zoomed = true
				FxCamera.Frame(landing, ZOOM_WIDTH, info.flight - elapsed + ZOOM_HOLD)
			end
		end,
	}
end

local function crackLines(userId: number, x: number, y: number, seconds: number)
	local rng = FxArena.rng
	local parts: { Part } = {}
	local center = FxDraw.At(x, y)
	for index = 1, FxArena.Count(CRACKS) do
		local theta = math.pi * (1 + index / (CRACKS + 1)) + rng:NextNumber(-0.2, 0.2)
		local reach = CRACK_LENGTH * rng:NextNumber(0.7, 1)
		local direction = Vector3.new(math.cos(theta), math.sin(theta), 0)
		local cframe = CFrame.lookAt(center, center + direction)
		local crack = FxKitArt.Piece("Crack", Vector3.new(CRACK_WIDTH, CRACK_WIDTH, 0.1), CRACK, cframe, seconds + 3)
		if crack then
			local goal = {
				Size = Vector3.new(CRACK_WIDTH, CRACK_WIDTH, reach),
				CFrame = cframe * CFrame.new(0, 0, -reach / 2),
			}
			FxArena.Tween(crack, FxArena.Real(seconds), goal, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			table.insert(parts, crack)
		end
	end
	scars[userId] = parts
end

local function heatRim(position: Vector3, seconds: number)
	local rim = FxKitArt.Piece("Rim", Vector3.one * RIM_SIZE, ORANGE, CFrame.new(position), FxArena.Real(seconds), {
		shape = Enum.PartType.Ball,
		transparency = 0.9,
	})
	if rim then
		local goal = { Transparency = 0.35, Size = Vector3.one * RIM_SIZE * 1.6, Color = HOT }
		FxArena.Tween(rim, FxArena.Real(seconds), goal)
	end
end

-- The second charge sits in the hole it opened, grinding: dirt and sparks fly, cracks spread, the ground shakes.
local function grinding(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local nextGrind = 0
	local first = info.samples[1]
	local floor = math.min(first[2], Terrain.HeightAt(FxArena.heights, first[1]))
	crackLines(info.userId, first[1], floor, info.flight)
	heatRim(FxDraw.At(first[1], first[2]), info.flight)
	FxDraw.Later(info.flight * 0.5, function()
		FxSound.Cue(WEAPON_ID, "Drill", FxDraw.At(first[1], first[2]), GRIND_PITCH)
	end)
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if body then
				local rng = FxArena.rng
				local jitter = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), 0) * GRIND_JITTER
				local angle = headings[info.userId] or -math.pi / 2
				local facing = CFrame.new(position + jitter) * CFrame.Angles(0, 0, angle)
				body:PivotTo(ArenaScale.OutFrame(facing * CFrame.Angles(elapsed * GRIND_SPIN, 0, 0)))
			end
			if elapsed >= nextGrind then
				nextGrind = elapsed + GRIND_EVERY
				local build = GRIND_START + (1 - GRIND_START) * math.clamp(elapsed / math.max(info.flight, 1e-3), 0, 1)
				FxDraw.Spray(position, math.ceil(4 * build), DIRT, 26 * build + 8, false, 0.8)
				FxDraw.Spray(position, math.ceil(3 * build), SPARKS, 30, true, SPARK_LIFE)
				FxCamera.Shake(GRIND_SHAKE * build)
			end
		end,
	}
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return if info.resting then { spin = 0, scale = HOLD_SCALE, trail = false } else { trailColor = ORANGE }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Shell" then
		return nil
	end
	if info.resting then
		local first = info.samples[1]
		FxSound.Cue(WEAPON_ID, "Drill", FxDraw.At(first[1], first[2]))
		return grinding(info)
	end
	return flying(info)
end

local function breakIn(x: number, y: number, radius: number)
	local center = FxDraw.At(x, y)
	FxDraw.Spray(center, 14, DIRT, 34, false, 1.2)
	FxKitArt.Smoke(center, 6, DUST, radius / 8)
	FxSound.Cue(WEAPON_ID, "Rumble", center)
end

-- The cracks flash hot and burst along their length, then fade.
local function blowCracks(userId: any)
	local parts = if type(userId) == "number" then scars[userId] else nil
	if not parts then
		return
	end
	scars[userId] = nil
	for _, crack in parts do
		if crack.Parent then
			crack.Color = HOT
			FxArena.Tween(crack, CRACK_FLASH, { Color = ORANGE })
			FxArena.Tween(crack, 0.6, { Transparency = 1 }, nil, nil, CRACK_FLASH)
			local tip = ArenaScale.In((crack.CFrame * CFrame.new(0, 0, -crack.Size.Z / 2)).Position)
			FxDraw.Spray(tip, 3, DIRT, 24, false, 0.9)
			task.delay(CRACK_FLASH + 0.7, crack.Destroy, crack)
		end
	end
end

-- A column of dirt and rock punches straight up out of the hole and crumbles.
local function pillar(x: number, y: number, radius: number)
	local surface = math.max(Terrain.HeightAt(FxArena.heights, x), y)
	local base = FxDraw.At(x, surface)
	local width = radius * PILLAR_WIDTH
	local tall = radius * PILLAR_HEIGHT
	local column = FxKitArt.Piece("Pillar", Vector3.new(width, 0.5, width), DIRT[1], CFrame.new(base), PILLAR_SECONDS)
	if column then
		local up = {
			Size = Vector3.new(width * 0.6, tall, width * 0.6),
			CFrame = CFrame.new(base + Vector3.new(0, tall / 2, 0)),
		}
		FxArena.Tween(column, PILLAR_SECONDS * 0.35, up, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		local crumble = { Transparency = 1, Size = Vector3.new(width * 1.4, tall * 0.8, width * 1.4) }
		FxArena.Tween(column, PILLAR_SECONDS * 0.65, crumble, nil, nil, PILLAR_SECONDS * 0.35)
	end
	FxKitArt.Smoke(base + Vector3.new(0, tall * 0.6, 0), 6, DUST, radius / 6)
end

-- The after-beat: rocks thrown up by the eruption rain back down around the hole and settle.
local function rockRain(x: number, radius: number)
	FxDraw.Later(RAIN_DELAY, function()
		FxSound.Cue(WEAPON_ID, "Rocks", FxDraw.At(x, Terrain.HeightAt(FxArena.heights, x)))
		local rng = FxArena.rng
		for _ = 1, FxArena.Count(RAIN_ROCKS) do
			local dropX = x + rng:NextNumber(-1, 1) * radius * RAIN_SPREAD
			local top = Terrain.HeightAt(FxArena.heights, dropX) + RAIN_HEIGHT * rng:NextNumber(0.6, 1)
			FxBits.Spawn({
				position = FxDraw.At(dropX, top),
				velocity = Vector3.new(rng:NextNumber(-4, 4), -rng:NextNumber(5, 15), 0),
				size = Vector3.one * rng:NextNumber(0.5, 1.1),
				color = FxArena.Pick(ROCKS),
				life = 2.5,
				gravity = 60,
				neon = false,
				grounded = true,
			})
		end
	end)
end

-- Underground blast: the cracks burst, a flash, the authored eruption, a rock pillar out of the hole and rocks that
-- come raining down a moment later.
local function eruption(userId: any, x: number, y: number, radius: number)
	local center = FxDraw.At(x, y)
	FxSound.Cue(WEAPON_ID, "Erupt", center)
	FxCamera.Flash()
	FxCamera.Frame(center + Vector3.new(0, radius, 0), RELEASE_WIDTH, RELEASE_SECONDS)
	FxVfx.Effect("BunkerBusterEruption", center, radius, 0)
	blowCracks(userId)
	pillar(x, y, radius)
	FxDraw.Spray(center, 26, ROCKS, 58, false, 1.8)
	FxDraw.Spray(center, 18, SPARKS, 44, true, SPARK_LIFE)
	FxDraw.Ring(x, y, radius * 0.3, radius * 1.8, 0.5, ORANGE)
	rockRain(x, radius)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local fx = data.fx
	local charge = if type(fx) == "table" then fx.charge else nil
	if charge == 2 then
		eruption(data.userId, x, y, radius)
	else
		breakIn(x, y, radius)
	end
end

return Kit
