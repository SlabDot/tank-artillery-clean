--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Match.ArenaConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Match.Terrain)
local FxArena = require(script.Parent:WaitForChild("FxArena"))
local FxPartPool = require(script.Parent:WaitForChild("FxPartPool"))

local SCORCH = SceneryConfig.Fx.Scorch
local LIFT = 0.1
local OVERHANG = 0.8
local FADE_STEP_SECONDS = 0.1
local MARK_WIDTH = 1.5
local SMOOTH = Enum.Material.SmoothPlastic

type Scorch = { part: Part, born: number, base: number }

local FxScorches = {}

local scorches: { [number]: Scorch } = {}
local pool: FxPartPool.Pool? = nil
local sinceFade = 0

local function remove(column: number)
	local scorch = scorches[column]
	if not scorch then
		return
	end
	scorches[column] = nil
	local owner = pool
	if owner then
		FxPartPool.Give(owner, scorch.part)
	end
end

function FxScorches.Reset(folder: Folder?)
	table.clear(scorches)
	sinceFade = 0
	pool = if folder then FxPartPool.new(folder, "Scorch") else nil
end

function FxScorches.Wipe(first: number, last: number)
	for column = first, last do
		remove(column)
	end
end

function FxScorches.Lay(x: number, crater: number)
	local owner = pool
	if not owner then
		return
	end
	local heights = FxArena.heights
	-- One mark per ~1.5 studs however fine the columns are, so a blast lays a handful of parts.
	local stride = math.max(1, math.round(MARK_WIDTH / ArenaConfig.ColumnWidth))
	local width = stride * ArenaConfig.ColumnWidth
	local now = os.clock()
	for column = Terrain.ColumnOf(x - crater), Terrain.ColumnOf(x + crater), stride do
		local center = Terrain.ColumnCenter(column)
		local closeness = 1 - math.abs(center - x) / (crater + width)
		if closeness > 0 and type(heights[column]) == "number" then
			remove(column)
			local rise = Terrain.HeightAt(heights, center + width / 2) - Terrain.HeightAt(heights, center - width / 2)
			local tilt = math.atan2(rise, width)
			local size = Vector3.new(width / math.cos(tilt), SCORCH.Thickness, ArenaConfig.Depth + OVERHANG)
			local surface = Terrain.HeightAt(heights, center)
			local position = FxArena.World(center, surface - SCORCH.Thickness / 2 + LIFT, 0)
			local cframe = CFrame.new(position) * CFrame.Angles(0, 0, tilt)
			local part = FxPartPool.Take(owner, cframe, size, SCORCH.Color, SMOOTH, Enum.PartType.Block)
			local base = SCORCH.Transparency + (1 - SCORCH.Transparency) * (1 - closeness) ^ 2
			part.Transparency = base
			scorches[column] = { part = part, born = now, base = base }
		end
	end
end

function FxScorches.Step(dt: number)
	sinceFade += dt
	if sinceFade < FADE_STEP_SECONDS then
		return
	end
	sinceFade = 0
	local now = os.clock()
	for column, scorch in scorches do
		local fading = (now - scorch.born - SCORCH.HoldSeconds) / SCORCH.FadeSeconds
		if fading >= 1 then
			remove(column)
		elseif fading > 0 then
			scorch.part.Transparency = scorch.base + (1 - scorch.base) * fading
		end
	end
end

return FxScorches
