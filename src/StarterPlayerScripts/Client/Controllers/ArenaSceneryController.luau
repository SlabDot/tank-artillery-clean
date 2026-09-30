--!strict
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)

local ArenaState = Packet("ArenaState")
local BlastResolved = Packet("BlastResolved")
local TurnState = Packet("TurnState")
local RoundState = Packet("RoundState")

local S = SceneryConfig.Scenery
local TAU = math.pi * 2

type Decor = { x: number, baseY: number, parts: { Part } }
type Cloud = { blobs: { { part: Part, dx: number, dy: number } }, x: number, y: number, z: number, speed: number }
type Foam = { part: Part, x: number, y: number, phase: number }

local ArenaSceneryController = {}

local player = Players.LocalPlayer
local janitor = Janitor.new()
local origin = Vector3.zero
local heights: Terrain.Heights = {}
local decor: { Decor } = {}
local clouds: { Cloud } = {}
local foams: { Foam } = {}
local driftDirection = 1
local driftBoost = 1
local animateClock = 0
local built = false

local function makePart(size: Vector3, color: Color3, position: Vector3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Size = size
	part.Color = color
	part.Position = position
	part.Parent = parent
	return part
end

local function makeBall(size: Vector3, color: Color3, position: Vector3, parent: Instance): Part
	local part = makePart(size, color, position, parent)
	part.Shape = Enum.PartType.Ball
	return part
end

local function world(x: number, y: number, z: number): Vector3
	return origin + Vector3.new(x, y, z)
end

local function jitter(color: Color3, rng: Random, amount: number): Color3
	local shift = rng:NextNumber(-amount, amount)
	return Color3.new(
		math.clamp(color.R + shift, 0, 1),
		math.clamp(color.G + shift, 0, 1),
		math.clamp(color.B + shift, 0, 1)
	)
end

local function buildSky(parent: Instance, theme: SceneryConfig.Theme)
	local size = S.SkySize
	local centerY = S.SkyBottomY + size.Y / 2
	local sky = makePart(size, theme.skyMid, world(Terrain.Width() / 2, centerY, -S.SkyDepth), parent)
	sky.Name = "Sky"

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(64, 256)
	gui.LightInfluence = 0
	gui.Parent = sky

	local frame = Instance.new("Frame")
	frame.BorderSizePixel = 0
	frame.BackgroundColor3 = Color3.new(1, 1, 1)
	frame.Size = UDim2.fromScale(1, 1)
	frame.Parent = gui

	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, theme.skyTop),
		ColorSequenceKeypoint.new(0.55, theme.skyMid),
		ColorSequenceKeypoint.new(1, theme.skyBottom),
	})
	gradient.Parent = frame
end

local function buildSun(parent: Instance, theme: SceneryConfig.Theme, rng: Random)
	local width = Terrain.Width()
	local position = world(width * rng:NextNumber(0.15, 0.85), S.SunHeight + rng:NextNumber(-12, 25), -S.SunDepth)
	local disc = makeBall(Vector3.one * S.SunSize, theme.sun, position, parent)
	disc.Name = if theme.moon then "Moon" else "Sun"
	disc.Material = Enum.Material.Neon
	for index, scale in { 1.7, 2.6, 4 } do
		local glow = makeBall(Vector3.one * S.SunSize * scale, theme.sun, position + Vector3.new(0, 0, -1 - index), parent)
		glow.Material = Enum.Material.Neon
		glow.Transparency = 0.7 + index * 0.08
	end
	if theme.moon then
		for _ = 1, 3 do
			local offset = Vector3.new(rng:NextNumber(-0.25, 0.25), rng:NextNumber(-0.25, 0.25), 2) * S.SunSize
			local crater = makeBall(Vector3.one * S.SunSize * rng:NextNumber(0.1, 0.2), theme.skyMid, position + offset, parent)
			crater.Transparency = 0.55
		end
	end
	if theme.stars then
		for _ = 1, S.StarCount do
			local size = rng:NextNumber(0.8, 2.2)
			local star = makeBall(
				Vector3.one * size,
				Color3.new(1, 1, 1),
				world(rng:NextNumber(-140, Terrain.Width() + 140), rng:NextNumber(150, 285), -S.SunDepth - 4),
				parent
			)
			star.Material = Enum.Material.Neon
			star.Transparency = rng:NextNumber(0.1, 0.5)
		end
	end
end

local function buildRidges(parent: Instance, theme: SceneryConfig.Theme, rng: Random)
	local width = Terrain.Width()
	for layer, depth in S.RidgeDepths do
		local columnWidth = S.RidgeColumnWidths[layer]
		local peak = S.RidgePeakHeights[layer]
		local color = theme.ridges[layer]:Lerp(theme.skyBottom, S.RidgeHaze[layer])
		local p1, p2, p3 = rng:NextNumber(0, TAU), rng:NextNumber(0, TAU), rng:NextNumber(0, TAU)
		local scale = rng:NextNumber(55, 95)
		local x = -S.RidgeSpan
		while x < width + S.RidgeSpan do
			local n = 0.45
				+ 0.35 * (1 - math.abs(math.sin(x / scale + p1)))
				+ 0.15 * math.sin(x / 29 + p2)
				+ 0.05 * math.sin(x / 13 + p3)
			local top = math.max(S.RidgeFloor, peak * n)
			local bottom = S.WaterTop
			makePart(
				Vector3.new(columnWidth + 0.6, top - bottom, S.RidgeThickness),
				color,
				world(x + columnWidth / 2, (top + bottom) / 2, -depth),
				parent
			)
			x += columnWidth
		end
	end
end

local function buildClouds(parent: Instance, theme: SceneryConfig.Theme, rng: Random)
	local width = Terrain.Width()
	for _ = 1, S.CloudCount do
		local scale = rng:NextNumber(0.7, 1.5)
		local cloud: Cloud = {
			blobs = {},
			x = rng:NextNumber(-S.CloudWrapSpan, width + S.CloudWrapSpan),
			y = rng:NextNumber(S.CloudHeightMin, S.CloudHeightMax),
			z = -rng:NextNumber(S.CloudDepthMin, S.CloudDepthMax),
			speed = rng:NextNumber(S.CloudDriftMin, S.CloudDriftMax),
		}
		local blobSpecs = {
			{ 0, 0, 38, 13, 10 },
			{ -16, -2, 24, 10, 8 },
			{ 15, -1, 26, 11, 8 },
		}
		for _, spec in blobSpecs do
			local part =
				makeBall(Vector3.new(spec[3], spec[4], spec[5]) * scale, theme.cloud, Vector3.zero, parent)
			part.Transparency = S.CloudTransparency
			table.insert(cloud.blobs, { part = part, dx = spec[1] * scale, dy = spec[2] * scale })
		end
		table.insert(clouds, cloud)
	end
end

local function placeCloud(cloud: Cloud)
	for _, blob in cloud.blobs do
		blob.part.Position = world(cloud.x + blob.dx, cloud.y + blob.dy, cloud.z)
	end
end

local function buildWater(parent: Instance, theme: SceneryConfig.Theme, rng: Random)
	local width = Terrain.Width()
	local span = width + S.RidgeSpan * 2
	local water = makePart(
		Vector3.new(span, S.WaterDepth, 50),
		theme.water,
		world(width / 2, S.WaterTop - S.WaterDepth / 2, 0),
		parent
	)
	water.Name = "Water"
	water.Transparency = 0.08

	local bedrock = makePart(
		Vector3.new(width, S.BedrockDepth, ArenaConfig.Depth),
		theme.bedrock,
		world(width / 2, S.WaterTop + S.BedrockDepth / 2, 0),
		parent
	)
	bedrock.Name = "Bedrock"

	for _ = 1, S.WaterFoamCount do
		local length = rng:NextNumber(14, 40)
		local x = rng:NextNumber(-S.RidgeSpan, width + S.RidgeSpan)
		local y = S.WaterTop - rng:NextNumber(1, 9)
		local part = makePart(Vector3.new(length, 0.5, 0.4), theme.foam, world(x, y, 25.4), parent)
		part.Material = Enum.Material.Neon
		part.Transparency = rng:NextNumber(0.4, 0.75)
		table.insert(foams, { part = part, x = x, y = y, phase = rng:NextNumber(0, TAU) })
	end
end

local function buildBackSlab(parent: Instance, theme: SceneryConfig.Theme)
	local step = S.SlabColumnStep
	local bottom = S.WaterTop
	for first = 1, ArenaConfig.Columns, step do
		local top = 0
		local last = math.min(first + step - 1, ArenaConfig.Columns)
		for column = first, last do
			top = math.max(top, heights[column] or 0)
		end
		local centerX = (first - 1 + (last - first + 1) / 2) * ArenaConfig.ColumnWidth
		makePart(
			Vector3.new((last - first + 1) * ArenaConfig.ColumnWidth + 0.1, top - bottom, S.SlabThickness),
			theme.slab,
			world(centerX, (top + bottom) / 2, -S.SlabOffset),
			parent
		)
	end
end

local function buildEdges(parent: Instance, theme: SceneryConfig.Theme)
	local width = Terrain.Width()
	local height = ArenaConfig.MaxHeight + S.PostExtraHeight
	for _, side in { -1, 1 } do
		local edge = if side < 0 then 0 else width
		local post = makePart(
			Vector3.new(S.PostWidth, height, ArenaConfig.Depth),
			theme.post,
			world(edge + side * S.PostWidth / 2, height / 2, 0),
			parent
		)
		post.Name = "EdgePost"
		local lampPosition = world(edge + side * S.PostWidth / 2, height + 3, 0)
		local lamp = makeBall(Vector3.one * 5, theme.lamp, lampPosition, parent)
		lamp.Material = Enum.Material.Neon
		local halo = makeBall(Vector3.one * 11, theme.lamp, lampPosition, parent)
		halo.Material = Enum.Material.Neon
		halo.Transparency = 0.85

		local wall = makePart(
			Vector3.new(0.4, height, ArenaConfig.Depth),
			theme.lamp,
			world(edge - side * 0.2, height / 2, 0),
			parent
		)
		wall.Material = Enum.Material.Neon
		wall.Transparency = S.WallTransparency
	end
end

local function buildTree(parts: { Part }, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random, parent: Instance)
	table.insert(parts, makePart(Vector3.new(1.1, 5, 1.1) * s, theme.trunk, base + Vector3.new(0, 2.5 * s, 0), parent))
	local leaf = theme.leaf[rng:NextInteger(1, #theme.leaf)]
	table.insert(parts, makeBall(Vector3.new(6, 5, 3.4) * s, leaf, base + Vector3.new(0, 6.3 * s, 0), parent))
	table.insert(
		parts,
		makeBall(Vector3.new(4.4, 3.6, 2.8) * s, jitter(leaf, rng, 0.06), base + Vector3.new(0.6 * s, 8.8 * s, 0), parent)
	)
end

local function buildPine(parts: { Part }, base: Vector3, s: number, theme: SceneryConfig.Theme, _rng: Random, parent: Instance)
	table.insert(parts, makePart(Vector3.new(0.9, 3, 0.9) * s, theme.trunk, base + Vector3.new(0, 1.5 * s, 0), parent))
	local widths = { 6, 4.6, 3.2, 1.8 }
	for tier, tierWidth in widths do
		local color = theme.leaf[(tier - 1) % #theme.leaf + 1]
		table.insert(
			parts,
			makePart(
				Vector3.new(tierWidth, 1.8, 1.8) * s,
				color,
				base + Vector3.new(0, (2.6 + (tier - 1) * 1.8) * s, 0),
				parent
			)
		)
	end
end

local function buildCactus(parts: { Part }, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random, parent: Instance)
	local color = theme.leaf[rng:NextInteger(1, #theme.leaf)]
	local upright = CFrame.Angles(0, 0, math.pi / 2)
	local function column(height: number, diameter: number, offset: Vector3)
		local part = makePart(Vector3.new(height, diameter, diameter) * s, color, Vector3.zero, parent)
		part.Shape = Enum.PartType.Cylinder
		part.CFrame = CFrame.new(base + offset * s) * upright
		table.insert(parts, part)
	end
	column(7, 1.8, Vector3.new(0, 3.5, 0))
	for _, side in { -1, 1 } do
		table.insert(parts, makePart(Vector3.new(1.9, 1, 1) * s, color, base + Vector3.new(side * 1.3, 2.8, 0) * s, parent))
		column(3.2, 1.1, Vector3.new(side * 2.2, 4.1, 0))
	end
end

local function buildRock(parts: { Part }, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random, parent: Instance)
	local color = jitter(theme.rock, rng, 0.06)
	local boulder = makeBall(Vector3.new(3, 2, 2.4) * s, color, base + Vector3.new(0, 0.7 * s, 0), parent)
	boulder.CFrame = boulder.CFrame * CFrame.Angles(0, 0, rng:NextNumber(-0.3, 0.3))
	table.insert(parts, boulder)
	table.insert(parts, makeBall(Vector3.new(1.5, 1.1, 1.4) * s, jitter(color, rng, 0.04), base + Vector3.new(2 * s, 0.3 * s, 0.4), parent))
end

local builders = {
	tree = buildTree,
	pine = buildPine,
	cactus = buildCactus,
	rock = buildRock,
}

local function buildDecor(parent: Instance, theme: SceneryConfig.Theme, rng: Random)
	local width = Terrain.Width()
	local placed: { number } = {}
	local tries = 0
	while #placed < S.BackDecorCount and tries < S.BackDecorCount * 5 do
		tries += 1
		local x = rng:NextNumber(S.DecorEdgeMargin, width - S.DecorEdgeMargin)
		local clear = true
		for _, other in placed do
			if math.abs(other - x) < S.BackDecorMinGap then
				clear = false
				break
			end
		end
		if clear then
			table.insert(placed, x)
			local baseY = Terrain.HeightAt(heights, x) - S.DecorSink
			local z = rng:NextNumber(S.BackDecorZMin, S.BackDecorZMax)
			local scale = rng:NextNumber(S.BackDecorScaleMin, S.BackDecorScaleMax)
			local kind = theme.decor[rng:NextInteger(1, #theme.decor)]
			local parts: { Part } = {}
			builders[kind](parts, world(x, baseY, z), scale, theme, rng, parent)
			table.insert(decor, { x = x, baseY = baseY, parts = parts })
		end
	end

	for _ = 1, S.FrontDecorCount do
		local x = rng:NextNumber(S.DecorEdgeMargin / 2, width - S.DecorEdgeMargin / 2)
		local baseY = Terrain.HeightAt(heights, x)
		local tall = rng:NextNumber(0.7, S.FrontDecorMaxHeight)
		local blade = makePart(
			Vector3.new(0.35, tall, 0.3),
			jitter(theme.tuft, rng, 0.07),
			world(x, baseY + tall / 2 - 0.1, S.FrontDecorZ + rng:NextNumber(-0.3, 0.3)),
			parent
		)
		blade.CFrame = blade.CFrame * CFrame.Angles(0, 0, rng:NextNumber(-0.4, 0.4))
		table.insert(decor, { x = x, baseY = baseY, parts = { blade } })
	end
end

local function pruneDecor(first: number, last: number)
	local lowX = (first - 1) * ArenaConfig.ColumnWidth - S.DecorEdgeMargin
	local highX = last * ArenaConfig.ColumnWidth + S.DecorEdgeMargin
	for index = #decor, 1, -1 do
		local item = decor[index]
		if item.x >= lowX and item.x <= highX and Terrain.HeightAt(heights, item.x) < item.baseY - S.DecorDropTolerance then
			for _, part in item.parts do
				part:Destroy()
			end
			table.remove(decor, index)
		end
	end
end

local function animate(dt: number)
	animateClock += dt
	for _, cloud in clouds do
		cloud.x += cloud.speed * driftDirection * driftBoost * dt
		local limit = Terrain.Width() + S.CloudWrapSpan
		if cloud.x > limit then
			cloud.x = -S.CloudWrapSpan
		elseif cloud.x < -S.CloudWrapSpan then
			cloud.x = limit
		end
		placeCloud(cloud)
	end
	for _, foam in foams do
		local bob = math.sin(animateClock * S.WaterBobSpeed + foam.phase) * S.WaterBobAmplitude
		foam.part.Position = world(foam.x, foam.y + bob, 25.4)
	end
end

local function clear()
	janitor:Cleanup()
	table.clear(decor)
	table.clear(clouds)
	table.clear(foams)
	table.clear(heights)
	built = false
end

local function isParticipant(tankData: any): boolean
	if type(tankData) ~= "table" then
		return false
	end
	for _, row in tankData do
		if type(row) == "table" and row.userId == player.UserId then
			return true
		end
	end
	return false
end

local function build(data: { [string]: any })
	clear()
	local heightsData, originData = data.heights, data.origin
	if type(heightsData) ~= "table" or typeof(originData) ~= "Vector3" or not isParticipant(data.tanks) then
		return
	end

	origin = originData
	heights = table.clone(heightsData)
	local seed = if type(data.seed) == "number" then data.seed else 0
	local rng = Random.new(seed)
	local themes = SceneryConfig.Themes
	local theme = themes[seed % #themes + 1]

	local folder = Instance.new("Folder")
	folder.Name = "ArenaScenery"
	folder.Parent = Workspace
	janitor:Add(folder, "Destroy")

	local ambient, outdoor = Lighting.Ambient, Lighting.OutdoorAmbient
	Lighting.Ambient = theme.ambient
	Lighting.OutdoorAmbient = theme.ambient
	janitor:Add(function()
		Lighting.Ambient = ambient
		Lighting.OutdoorAmbient = outdoor
	end)

	buildSky(folder, theme)
	buildSun(folder, theme, rng)
	buildRidges(folder, theme, rng)
	buildClouds(folder, theme, rng)
	buildWater(folder, theme, rng)
	buildBackSlab(folder, theme)
	buildEdges(folder, theme)
	buildDecor(folder, theme, rng)
	for _, cloud in clouds do
		placeCloud(cloud)
	end

	local accumulator = 0
	local step = 1 / S.AnimateRate
	janitor:Add(RunService.Heartbeat:Connect(function(dt: number)
		accumulator += dt
		if accumulator < step then
			return
		end
		animate(accumulator)
		accumulator = 0
	end))
	built = true
end

function ArenaSceneryController:Init() end

function ArenaSceneryController:Start()
	ArenaState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			build(data)
		end
	end)

	BlastResolved.OnClientEvent:Connect(function(data: any)
		if not built or type(data) ~= "table" then
			return
		end
		local first, last, slice = data.first, data.last, data.slice
		if type(first) ~= "number" or type(last) ~= "number" or type(slice) ~= "table" then
			return
		end
		for offset, height in slice do
			if type(height) == "number" then
				heights[first + offset - 1] = height
			end
		end
		pruneDecor(first, last)
	end)

	TurnState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.wind) ~= "number" then
			return
		end
		if data.wind ~= 0 then
			driftDirection = if data.wind > 0 then 1 else -1
		end
		driftBoost = 1 + S.CloudWindInfluence * math.min(1, math.abs(data.wind) / ArenaConfig.WindMax)
	end)

	RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.phase == "Lobby" and built then
			clear()
		end
	end)
end

return ArenaSceneryController
