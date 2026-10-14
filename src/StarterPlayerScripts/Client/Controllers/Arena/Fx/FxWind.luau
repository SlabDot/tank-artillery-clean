--!strict
-- The wind made visible: soft comet-shaped gusts that fade in, swoosh along the wind with a gentle wobble and fade out,
-- then blow in again somewhere else. Stronger wind shows more of them, longer and faster.

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("./ArenaScale")
local FxArena = require("./FxArena")
local FxMover = require("./FxMover")
local SceneryParts = require("./SceneryParts")
local SceneryView = require("./SceneryView")

local WIND = SceneryConfig.Fx.Wind
local STREAK_COLOR = Color3.fromRGB(240, 246, 255)
local STREAKS_PER_STUDS = 600
local EDGE_SPILL = 20
local HOLDER_SIZE = Vector3.new(0.2, 0.2, 0.2)
local BEAM_SEGMENTS = 12
local LIGHT_EMISSION = 0.35
-- Where along the streak it is fully drawn (0 tail, 1 head): both ends fade, the tail longest.
local FADE_IN, FADE_OUT = 0.45, 0.85
-- Turns an attachment so its axis points up: a beam bends along its attachments' axes.
local AXIS_UP = Vector3.new(0, 0, 90)

type Streak = {
	part: Part,
	beam: Beam,
	tail: Attachment,
	head: Attachment,
	x: number,
	y: number,
	z: number,
	speedMul: number,
	baseLength: number,
	length: number,
	drawnX: number,
	life: number,
	duration: number,
	phase: number,
}

local FxWind = {}

local streaks: { Streak } = {}
local shown = 0
local span = 0
local strength = 0

local function flightY(streak: Streak): number
	local heights = FxArena.heights
	if #heights == 0 then
		return streak.y
	end
	local x = math.clamp(streak.x, 0, Terrain.Width(heights))
	return math.max(streak.y, Terrain.HeightAt(heights, x) + WIND.Clearance)
end

-- Its tail upwind and its head downwind, so a gust points the way the wind blows.
local function stretch(streak: Streak, direction: number)
	local half = ArenaScale.Studs(streak.length / 2)
	streak.tail.Position = Vector3.new(-half * direction, 0, 0)
	streak.head.Position = Vector3.new(half * direction, 0, 0)
end

-- Fades in and out over its life, brightest midway, and bends in a slow wave.
local function paint(streak: Streak)
	local swell = math.sin(math.pi * math.clamp(streak.life, 0, 1))
	local alpha = 1 - (1 - WIND.Transparency) * swell * (0.6 + 0.4 * strength)
	streak.beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(FADE_IN, alpha),
		NumberSequenceKeypoint.new(FADE_OUT, alpha),
		NumberSequenceKeypoint.new(1, 1),
	})
	local bend = ArenaScale.Studs(streak.length * WIND.Curl * math.sin(streak.phase + streak.life * math.pi * 2))
	streak.beam.CurveSize0 = bend
	streak.beam.CurveSize1 = -bend
end

local function blowIn(streak: Streak)
	local rng = FxArena.rng
	streak.x = rng:NextNumber(-EDGE_SPILL, span - EDGE_SPILL)
	streak.y = rng:NextNumber(WIND.MinY, WIND.MaxY)
	streak.life = 0
	streak.duration = rng:NextNumber(WIND.LifeMin, WIND.LifeMax)
	streak.phase = rng:NextNumber(0, math.pi * 2)
end

function FxWind.Resize()
	local wind = FxArena.wind
	strength = math.min(1, math.abs(wind) / ArenaConfig.WindMax)
	shown = if math.abs(wind) < WIND.MinWind then 0 else math.ceil(#streaks * strength)
	local direction = if wind < 0 then -1 else 1
	for index, streak in streaks do
		streak.beam.Enabled = index <= shown
		streak.length = streak.baseLength * (0.5 + strength)
		stretch(streak, direction)
	end
end

local function makeStreak(folder: Folder, rng: Random): Streak
	local part = SceneryParts.Part("Streak", HOLDER_SIZE, STREAK_COLOR, CFrame.new(), folder, { transparency = 1 })
	local tail, head = Instance.new("Attachment"), Instance.new("Attachment")
	tail.Orientation, head.Orientation = AXIS_UP, AXIS_UP
	tail.Parent, head.Parent = part, part
	local beam = Instance.new("Beam")
	beam.Attachment0, beam.Attachment1 = tail, head
	beam.Color = ColorSequence.new(STREAK_COLOR)
	beam.Width0 = ArenaScale.Studs(WIND.TailWidth)
	beam.Width1 = ArenaScale.Studs(WIND.HeadWidth)
	beam.FaceCamera = true
	beam.Segments = BEAM_SEGMENTS
	beam.LightEmission = LIGHT_EMISSION
	beam.LightInfluence = 0
	beam.Enabled = false
	beam.Parent = part
	local x = rng:NextNumber(-EDGE_SPILL, span - EDGE_SPILL)
	local baseLength = WIND.Length * rng:NextNumber(0.6, 1.4)
	return {
		part = part,
		beam = beam,
		tail = tail,
		head = head,
		x = x,
		y = rng:NextNumber(WIND.MinY, WIND.MaxY),
		z = rng:NextNumber(WIND.ZMin, WIND.ZMax),
		speedMul = rng:NextNumber(0.7, 1.4),
		baseLength = baseLength,
		length = baseLength,
		drawnX = x,
		-- Started at random points of their lives, so the first gusts don't all fade in together.
		life = rng:NextNumber(0, 1),
		duration = rng:NextNumber(WIND.LifeMin, WIND.LifeMax),
		phase = rng:NextNumber(0, math.pi * 2),
	}
end

function FxWind.Build(folder: Folder?)
	table.clear(streaks)
	shown = 0
	if not folder then
		return
	end
	local rng = FxArena.rng
	local width = Terrain.Width(FxArena.heights)
	span = width + EDGE_SPILL * 2
	local count = math.ceil(WIND.StreakCount * math.max(1, width / STREAKS_PER_STUDS))
	for _ = 1, FxArena.Count(count) do
		local streak = makeStreak(folder, rng)
		streak.part.CFrame = ArenaScale.OutFrame(CFrame.new(FxArena.World(streak.x, flightY(streak), streak.z)))
		table.insert(streaks, streak)
	end
	FxWind.Resize()
end

function FxWind.Step(dt: number)
	if shown == 0 then
		return
	end
	local half = span / 2
	local center = span / 2 - EDGE_SPILL
	local push = FxArena.wind * WIND.Speed * dt
	for index = 1, shown do
		local streak = streaks[index]
		streak.life += dt / streak.duration
		if streak.life >= 1 then
			blowIn(streak)
		end
		streak.x += push * streak.speedMul
		if streak.x > center + half then
			streak.x -= span
		elseif streak.x < center - half then
			streak.x += span
		end
		local reach = streak.length
		if SceneryView.Sees(streak.x, streak.z, reach) or SceneryView.Sees(streak.drawnX, streak.z, reach) then
			FxMover.Queue(streak.part, CFrame.new(FxArena.World(streak.x, flightY(streak), streak.z)))
			streak.drawnX = streak.x
			paint(streak)
		end
	end
end

return FxWind
