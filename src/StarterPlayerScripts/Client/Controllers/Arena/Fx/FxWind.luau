--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local FxArena = require("./FxArena")
local FxMover = require("./FxMover")
local SceneryParts = require("./SceneryParts")
local SceneryView = require("./SceneryView")

local WIND = SceneryConfig.Fx.Wind
local STREAK_COLOR = Color3.fromRGB(240, 246, 255)
local STREAK_THICKNESS = 0.12
local STREAKS_PER_STUDS = 600
local EDGE_SPILL = 20

type Streak = { part: Part, x: number, y: number, z: number, speedMul: number, baseLength: number, drawnX: number }

local FxWind = {}

local streaks: { Streak } = {}
local shown = 0
local span = 0

local function flightY(streak: Streak): number
	local heights = FxArena.heights
	if #heights == 0 then
		return streak.y
	end
	local x = math.clamp(streak.x, 0, Terrain.Width(heights))
	return math.max(streak.y, Terrain.HeightAt(heights, x) + WIND.Clearance)
end

function FxWind.Resize()
	local wind = FxArena.wind
	local strength = math.min(1, math.abs(wind) / ArenaConfig.WindMax)
	shown = if math.abs(wind) < WIND.MinWind then 0 else math.ceil(#streaks * strength)
	for index, streak in streaks do
		streak.part.Transparency = if index <= shown then WIND.Transparency else 1
		streak.part.Size = Vector3.new(streak.baseLength * (0.5 + strength), STREAK_THICKNESS, STREAK_THICKNESS)
	end
end

function FxWind.Build(folder: Folder?)
	table.clear(streaks)
	shown = 0
	if not folder then
		return
	end
	local rng = FxArena.rng
	local look: SceneryParts.Look = { material = Enum.Material.Neon, transparency = 1 }
	local size = Vector3.new(1, STREAK_THICKNESS, STREAK_THICKNESS)
	local width = Terrain.Width(FxArena.heights)
	span = width + EDGE_SPILL * 2
	local count = math.ceil(WIND.StreakCount * math.max(1, width / STREAKS_PER_STUDS))
	for _ = 1, FxArena.Count(count) do
		local x = rng:NextNumber(-EDGE_SPILL, width + EDGE_SPILL)
		local z = rng:NextNumber(WIND.ZMin, WIND.ZMax)
		local streak: Streak = {
			part = nil :: any,
			x = x,
			y = rng:NextNumber(WIND.MinY, WIND.MaxY),
			z = z,
			speedMul = rng:NextNumber(0.7, 1.4),
			baseLength = WIND.Length * rng:NextNumber(0.6, 1.4),
			drawnX = x,
		}
		local at = CFrame.new(FxArena.World(x, flightY(streak), z))
		streak.part = SceneryParts.Part("Streak", size, STREAK_COLOR, at, folder, look)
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
		streak.x += push * streak.speedMul
		if streak.x > center + half then
			streak.x -= span
		elseif streak.x < center - half then
			streak.x += span
		end
		local reach = streak.baseLength
		if SceneryView.Sees(streak.x, streak.z, reach) or SceneryView.Sees(streak.drawnX, streak.z, reach) then
			FxMover.Queue(streak.part, CFrame.new(FxArena.World(streak.x, flightY(streak), streak.z)))
			streak.drawnX = streak.x
		end
	end
end

return FxWind
