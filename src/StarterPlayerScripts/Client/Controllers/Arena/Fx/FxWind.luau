--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Match.ArenaConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Match.Terrain)
local FxArena = require(script.Parent:WaitForChild("FxArena"))
local FxMover = require(script.Parent:WaitForChild("FxMover"))
local SceneryParts = require(script.Parent:WaitForChild("SceneryParts"))
local SceneryView = require(script.Parent:WaitForChild("SceneryView"))

local WIND = SceneryConfig.Fx.Wind
local STREAK_COLOR = Color3.fromRGB(240, 246, 255)
local STREAK_THICKNESS = 0.12

type Streak = { part: Part, x: number, y: number, z: number, speedMul: number, baseLength: number, drawnX: number }

local FxWind = {}

local streaks: { Streak } = {}
local shown = 0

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
	for _ = 1, FxArena.Count(WIND.StreakCount) do
		local x = rng:NextNumber(-0.5, 0.5) * WIND.Span + Terrain.Width() / 2
		local y = rng:NextNumber(WIND.MinY, WIND.MaxY)
		local z = rng:NextNumber(WIND.ZMin, WIND.ZMax)
		local part = SceneryParts.Part("Streak", size, STREAK_COLOR, CFrame.new(FxArena.World(x, y, z)), folder, look)
		table.insert(streaks, {
			part = part,
			x = x,
			y = y,
			z = z,
			speedMul = rng:NextNumber(0.7, 1.4),
			baseLength = WIND.Length * rng:NextNumber(0.6, 1.4),
			drawnX = x,
		})
	end
	FxWind.Resize()
end

function FxWind.Step(dt: number)
	if shown == 0 then
		return
	end
	local half = WIND.Span / 2
	local center = Terrain.Width() / 2
	local push = FxArena.wind * WIND.Speed * dt
	for index = 1, shown do
		local streak = streaks[index]
		streak.x += push * streak.speedMul
		if streak.x > center + half then
			streak.x -= WIND.Span
		elseif streak.x < center - half then
			streak.x += WIND.Span
		end
		local reach = streak.baseLength
		if SceneryView.Sees(streak.x, streak.z, reach) or SceneryView.Sees(streak.drawnX, streak.z, reach) then
			FxMover.Queue(streak.part, CFrame.new(FxArena.World(streak.x, streak.y, streak.z)))
			streak.drawnX = streak.x
		end
	end
end

return FxWind
