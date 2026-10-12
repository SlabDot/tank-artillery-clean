--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Match.ArenaConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local SceneryContext = require(script.Parent:WaitForChild("SceneryContext"))
local SceneryParts = require(script.Parent:WaitForChild("SceneryParts"))

local EDGES = SceneryConfig.Scenery.Edges
local LAMP_DIAMETER = 5
local HALO_DIAMETER = 11
local HALO_TRANSPARENCY = 0.85
local WALL_THICKNESS = 0.4

local SceneryBounds = {}

local function buildSide(context: SceneryContext.Context, folder: Folder, side: number)
	local theme = context.theme
	local height = ArenaConfig.MaxHeight + EDGES.PostExtraHeight
	local edge = if side < 0 then 0 else context.width
	local postX = edge + side * EDGES.PostWidth / 2
	local model = SceneryParts.Model(if side < 0 then "LeftEdge" else "RightEdge", folder)

	local postAt = SceneryContext.World(context, postX, height / 2, 0)
	local postSize = Vector3.new(EDGES.PostWidth, height, ArenaConfig.Depth)
	SceneryParts.Part("Post", postSize, theme.post, CFrame.new(postAt), model)

	local lampAt = SceneryContext.World(context, postX, height + 3, 0)
	SceneryParts.Ball("Lamp", LAMP_DIAMETER, theme.lamp, lampAt, model, { material = Enum.Material.Neon })
	SceneryParts.Ball("Halo", HALO_DIAMETER, theme.lamp, lampAt, model, {
		material = Enum.Material.Neon,
		transparency = HALO_TRANSPARENCY,
	})

	local wallAt = SceneryContext.World(context, edge - side * WALL_THICKNESS / 2, height / 2, 0)
	local wallSize = Vector3.new(WALL_THICKNESS, height, ArenaConfig.Depth)
	SceneryParts.Part("Wall", wallSize, theme.lamp, CFrame.new(wallAt), model, {
		material = Enum.Material.Neon,
		transparency = EDGES.WallTransparency,
	})
end

function SceneryBounds.Build(context: SceneryContext.Context)
	-- The camera stops at the map edges, so on art maps a post only ever shows as a strip down the screen edge.
	local backdrop = context.theme.backdrop
	if backdrop == "layers" or backdrop == "sprites" then
		return
	end
	local folder = SceneryParts.Folder("Bounds", context.root)
	buildSide(context, folder, -1)
	buildSide(context, folder, 1)
end

return SceneryBounds
