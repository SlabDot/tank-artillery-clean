--!strict
local RunService = game:GetService("RunService")

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local GREEN = SceneryConfig.Fx.Special.GrowColor
local LEAF_COLORS = { GREEN, Color3.fromRGB(80, 170, 60), Color3.fromRGB(170, 230, 110) }
local STEM_COLOR = Color3.fromRGB(96, 170, 70)
local ROOT_COLOR = Color3.fromRGB(120, 86, 50)
local DIRT = { ROOT_COLOR, Color3.fromRGB(150, 110, 70), Color3.fromRGB(96, 70, 44) }
local FLECK_EVERY = 0.07
local FLECK_LIFE = 0.8
local DIG_EVERY = 0.08
local DIG_SPEED = 9
local DIG_WIGGLE = 0.45
local DIG_WIGGLE_SPEED = 26
local DIG_SINK = 0.6
local SEEDLING_HEIGHT = 0.4
local SEEDLING_FALLBACK = 2
local ROOTS = 7
local ROOT_SECONDS = 0.9
local ROOT_WIDTH = 0.35
local SPROUT_DELAY = 0.15
local SPROUT_HEIGHT = 0.5
local SPROUT_GROW = 0.35
local SPROUT_WAVE = 1
local SPROUT_SINK = 0.4
local WAVE_SPEED = 9
local WAVE_SWING = 0.45

local Kit: FxKitTypes.Kit = {}

type Sprout = { stem: Part, leaves: { Part } }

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

local function backOut(t: number): number
	local overshoot = 1.70158
	return 1 + (overshoot + 1) * (t - 1) ^ 3 + overshoot * (t - 1) ^ 2
end

local function newSprout(folder: Instance): Sprout
	local stem = SceneryParts.Part("Stem", Vector3.one * 0.1, STEM_COLOR, CFrame.new(), folder)
	local leaves = {}
	for index = 1, 2 do
		table.insert(leaves, SceneryParts.Blob("Leaf", Vector3.one * 0.1, LEAF_COLORS[index], CFrame.new(), folder))
	end
	return { stem = stem, leaves = leaves }
end

-- Poses a sprout `height` studs tall growing out of `base`, its leaves waving by `wave` (-1 to 1).
local function pose(sprout: Sprout, base: Vector3, height: number, wave: number)
	local h = math.max(height, 0.05)
	local lean = wave * 0.12
	local top = base + Vector3.new(math.sin(lean) * h, math.cos(lean) * h, 0)
	sprout.stem.Size = ArenaScale.Vector(Vector3.new(h * 0.12, h, h * 0.12))
	sprout.stem.CFrame = ArenaScale.OutFrame(CFrame.new((base + top) / 2) * CFrame.Angles(0, 0, -lean))
	for index, leaf in sprout.leaves do
		local side = if index == 1 then -1 else 1
		local tilt = side * (0.45 + WAVE_SWING * wave * side)
		leaf.Size = ArenaScale.Vector(Vector3.new(h * 0.6, h * 0.24, h * 0.1))
		local frame = CFrame.new(top) * CFrame.Angles(0, 0, tilt) * CFrame.new(side * h * 0.28, 0, 0.1)
		leaf.CFrame = ArenaScale.OutFrame(frame)
	end
end

local function destroySprout(sprout: Sprout)
	sprout.stem:Destroy()
	for _, leaf in sprout.leaves do
		leaf:Destroy()
	end
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return { spin = if info.resting then 0 else 1.5, trailColor = GREEN }
end

local function shedLeaves(): FxKitTypes.Rider
	local nextFleck = 0
	return {
		Step = function(elapsed: number, position: Vector3)
			if elapsed < nextFleck then
				return
			end
			nextFleck = elapsed + FLECK_EVERY
			local rng = FxArena.rng
			local size = rng:NextNumber(0.3, 0.55)
			FxBits.Spawn({
				position = position,
				velocity = Vector3.new(rng:NextNumber(-4, 4), rng:NextNumber(-1, 4), 0),
				size = Vector3.new(size, size * 0.25, size),
				color = FxArena.Pick(LEAF_COLORS),
				life = FLECK_LIFE,
				gravity = 8,
				neon = false,
				grounded = false,
			})
		end,
	}
end

local function kickDirt(position: Vector3)
	local rng = FxArena.rng
	FxBits.Spawn({
		position = position,
		velocity = Vector3.new(rng:NextNumber(-1, 1) * DIG_SPEED * 0.6, rng:NextNumber(0.6, 1) * DIG_SPEED, 0),
		size = Vector3.one * rng:NextNumber(0.25, 0.45),
		color = FxArena.Pick(DIRT),
		life = 0.7,
		gravity = 40,
		neon = false,
		grounded = true,
	})
end

-- Planted, the seed wiggles itself into the ground, kicking up dirt, while a seedling pokes out of its top.
local function plant(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local spot = info.samples[1]
	local where = FxDraw.At(spot[1], spot[2])
	FxSound.Cue(info.weaponId, "Plant", where)
	local folder = FxDraw.Folder()
	local seedling = if folder then newSprout(folder) else nil
	local nextDig = 0
	local tall: number? = nil
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			local progress = math.clamp(elapsed / math.max(info.flight, 1e-3), 0, 1)
			local sink = Vector3.new(0, -DIG_SINK * progress, 0)
			if body then
				tall = tall or ArenaScale.Unstuds(body:GetExtentsSize().Y)
				local wiggle = math.sin(elapsed * DIG_WIGGLE_SPEED) * DIG_WIGGLE * (1 - progress * 0.5)
				body:PivotTo(CFrame.new(ArenaScale.Out(position + sink)) * CFrame.Angles(0, 0, wiggle))
			end
			if elapsed >= nextDig then
				nextDig = elapsed + DIG_EVERY
				kickDirt(where)
			end
			if seedling then
				local height = tall or SEEDLING_FALLBACK
				local top = where + sink + Vector3.new(0, height * 0.45, 0)
				pose(seedling, top, height * SEEDLING_HEIGHT * backOut(progress), math.sin(elapsed * WAVE_SPEED))
			end
		end,
		Finish = function()
			if seedling then
				destroySprout(seedling)
			end
		end,
	}
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	return if info.resting then plant(info) else shedLeaves()
end

local function root(start: Vector3, angle: number, length: number)
	local rng = FxArena.rng
	local previous = start
	for segment = 1, 2 do
		local bend = angle + math.rad(rng:NextNumber(-20, 20))
		local point = previous + Vector3.new(math.cos(bend), math.sin(bend), 0) * length / 2
		local cframe = CFrame.lookAt((previous + point) / 2, point)
		local width = ROOT_WIDTH / segment
		local color = ROOT_COLOR:Lerp(GREEN, rng:NextNumber(0, 0.4))
		local part = FxDraw.Neon("Root", Vector3.new(width, width, 0.1), color, cframe, ROOT_SECONDS)
		if not part then
			return
		end
		part.Material = Enum.Material.SmoothPlastic
		FxArena.Tween(part, ROOT_SECONDS * 0.3, { Size = Vector3.new(width, width, length / 2) })
		FxArena.Tween(part, ROOT_SECONDS * 0.5, { Transparency = 1 }, nil, nil, ROOT_SECONDS * 0.5)
		previous = point
	end
end

-- The after-beat: the scout pops up on top of its new hill, waves both leaves "ta-da!", then ducks back down.
local function tada(x: number, radius: number)
	local folder = FxDraw.Folder()
	if not folder then
		return
	end
	local sprout = newSprout(folder)
	local height = radius * SPROUT_HEIGHT
	FxSound.Cue("SproutScout", "Tada", FxDraw.At(x, Terrain.HeightAt(FxArena.heights, x)))
	local total = SPROUT_GROW + SPROUT_WAVE + SPROUT_SINK
	animate(total, function(t: number): boolean
		if not sprout.stem.Parent then
			return false
		end
		local seconds = t * total
		local base = FxDraw.At(x, Terrain.HeightAt(FxArena.heights, x))
		local grown = if seconds < SPROUT_GROW
			then backOut(seconds / SPROUT_GROW)
			else 1 - math.max(0, seconds - SPROUT_GROW - SPROUT_WAVE) / SPROUT_SINK
		local wave = if seconds < SPROUT_GROW then 0 else math.sin((seconds - SPROUT_GROW) * WAVE_SPEED)
		pose(sprout, base - Vector3.new(0, 0.3, 0), height * math.max(grown, 0), wave)
		if t >= 1 then
			destroySprout(sprout)
		end
		return true
	end)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 or type(data.fx) ~= "table" or not data.fx.roots then
		return
	end
	local base = FxDraw.At(x, y)
	FxSound.Cue(data.weaponId, "Grow", base)
	local rng = FxArena.rng
	for index = 1, FxArena.Count(ROOTS) do
		local angle = math.rad(-180 + 180 * (index - 0.5) / ROOTS + rng:NextNumber(-8, 8))
		root(base, angle, radius * rng:NextNumber(0.5, 0.9))
	end
	for _ = 1, FxArena.Count(6) do
		kickDirt(base)
	end
	local sproutX = x
	FxDraw.Later(SPROUT_DELAY, function()
		tada(sproutX, radius)
	end)
end

return Kit
