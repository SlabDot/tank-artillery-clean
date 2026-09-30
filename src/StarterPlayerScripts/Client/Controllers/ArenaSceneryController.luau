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
local ClientSettings = require(ReplicatedStorage.Shared.Util.ClientSettings)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)

local ArenaState = Packet("ArenaState")
local BlastResolved = Packet("BlastResolved")
local TurnState = Packet("TurnState")
local RoundState = Packet("RoundState")

local S = SceneryConfig.Scenery
local TAU = math.pi * 2
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local FOAM_Z = 25.4
local WATER_FRONT_Z = 25

type Decor = { x: number, baseY: number, parts: { Part } }
type Blob = { part: Part, dx: number, dy: number, dz: number }
type Cloud = { blobs: { Blob }, x: number, y: number, z: number, speed: number }
type Foam = { part: Part, x: number, y: number, phase: number }
type Twinkle = { part: Part, base: number, phase: number }
type Bird = { left: Part, right: Part, x: number, y: number, z: number, speed: number, phase: number, span: number }
type Rigged = { part: Part, offset: Vector3 }
type Balloon = { parts: { Rigged }, flame: Part, x: number, y: number, z: number, phase: number }

local ArenaSceneryController = {}

local player = Players.LocalPlayer
local janitor = Janitor.new()
local origin = Vector3.zero
local heights: Terrain.Heights = {}
local decor: { Decor } = {}
local clouds: { Cloud } = {}
local foams: { Foam } = {}
local twinkles: { Twinkle } = {}
local birds: { Bird } = {}
local balloons: { Balloon } = {}
local sunRays: { { part: Part, angle: number } } = {}
local sunCenter = Vector3.zero
local sky: Part? = nil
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

-- Ball parts are forced round; a sphere mesh keeps the requested proportions for puffy clouds and canopies.
local function makeBlob(size: Vector3, color: Color3, position: Vector3, parent: Instance): Part
	local part = makePart(size, color, position, parent)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
	return part
end

local function makeWedge(size: Vector3, color: Color3, cframe: CFrame, parent: Instance): WedgePart
	local wedge = Instance.new("WedgePart")
	wedge.Anchored = true
	wedge.CanCollide = false
	wedge.CanQuery = false
	wedge.CanTouch = false
	wedge.CastShadow = false
	wedge.Material = Enum.Material.SmoothPlastic
	wedge.TopSurface = Enum.SurfaceType.Smooth
	wedge.BottomSurface = Enum.SurfaceType.Smooth
	wedge.Size = size
	wedge.Color = color
	wedge.CFrame = cframe
	wedge.Parent = parent
	return wedge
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

local function paintGradient(part: Part, face: Enum.NormalId, keys: { ColorSequenceKeypoint })
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(64, 256)
	gui.LightInfluence = 0
	gui.Parent = part

	local frame = Instance.new("Frame")
	frame.BorderSizePixel = 0
	frame.BackgroundColor3 = WHITE
	frame.Size = UDim2.fromScale(1, 1)
	frame.Parent = gui

	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new(keys)
	gradient.Parent = frame
end

local function buildSky(parent: Instance, theme: SceneryConfig.Theme)
	local part = makePart(S.SkySize, theme.skyMid, world(Terrain.Width() / 2, 0, -S.SkyDepth), parent)
	part.Name = "Sky"
	paintGradient(part, Enum.NormalId.Back, {
		ColorSequenceKeypoint.new(0, theme.skyTop),
		ColorSequenceKeypoint.new(0.45, theme.skyMid),
		ColorSequenceKeypoint.new(0.8, theme.skyBottom),
		ColorSequenceKeypoint.new(1, theme.skyBottom:Lerp(theme.sun, S.SkyGlowBlend)),
	})
	sky = part
end

-- The sky rides with the camera so no zoom level or shell chase can ever look past its edge.
local function followSky()
	local part, camera = sky, Workspace.CurrentCamera
	if not part or not camera then
		return
	end
	local eye = camera.CFrame.Position
	part.Position = Vector3.new(eye.X, eye.Y, origin.Z - S.SkyDepth)
end

local function buildSunRays(parent: Instance, theme: SceneryConfig.Theme)
	for index = 1, S.SunRayCount do
		local length = S.SunSize * S.SunRayLength * (if index % 2 == 0 then 1 else 0.72)
		local ray = makePart(Vector3.new(length, S.SunRayWidth, 0.4), theme.sun, sunCenter, parent)
		ray.Material = Enum.Material.Neon
		ray.Transparency = S.SunRayTransparency
		table.insert(sunRays, { part = ray, angle = (index - 1) * math.pi / S.SunRayCount })
	end
end

local function buildSun(parent: Instance, theme: SceneryConfig.Theme, rng: Random)
	local width = Terrain.Width()
	local position = world(width * rng:NextNumber(0.15, 0.85), S.SunHeight + rng:NextNumber(-12, 25), -S.SunDepth)
	sunCenter = position
	local disc = makeBall(Vector3.one * S.SunSize, theme.sun, position, parent)
	disc.Name = if theme.moon then "Moon" else "Sun"
	disc.Material = Enum.Material.Neon
	for index, scale in { 1.35, 1.8, 2.6, 4 } do
		local glow = makeBall(Vector3.one * S.SunSize * scale, theme.sun, position + Vector3.new(0, 0, -1 - index), parent)
		glow.Material = Enum.Material.Neon
		glow.Transparency = 0.62 + index * 0.08
	end
	if theme.moon then
		for _ = 1, 3 do
			local offset = Vector3.new(rng:NextNumber(-0.25, 0.25), rng:NextNumber(-0.25, 0.25), 2) * S.SunSize
			local crater = makeBall(Vector3.one * S.SunSize * rng:NextNumber(0.1, 0.2), theme.skyMid, position + offset, parent)
			crater.Transparency = 0.55
		end
	else
		sunCenter = position + Vector3.new(0, 0, -7)
		buildSunRays(parent, theme)
	end
	if theme.stars then
		for _ = 1, S.StarCount do
			local size = rng:NextNumber(0.8, 2.4)
			local star = makeBall(
				Vector3.one * size,
				WHITE,
				world(rng:NextNumber(-220, Terrain.Width() + 220), rng:NextNumber(150, 320), -S.SunDepth - 4),
				parent
			)
			star.Material = Enum.Material.Neon
			local base = rng:NextNumber(0.1, 0.45)
			star.Transparency = base
			table.insert(twinkles, { part = star, base = base, phase = rng:NextNumber(0, TAU) })
		end
	end
end

local function ridgeHeight(x: number, peak: number, p1: number, p2: number, p3: number, scale: number): number
	local n = 0.45
		+ 0.35 * (1 - math.abs(math.sin(x / scale + p1)))
		+ 0.15 * math.sin(x / 29 + p2)
		+ 0.05 * math.sin(x / 13 + p3)
	return math.max(S.RidgeFloor, peak * n)
end

local function buildRidges(parent: Instance, theme: SceneryConfig.Theme, rng: Random)
	local width = Terrain.Width()
	local bottom = S.WaterTop - S.RidgeSink
	for layer, depth in S.RidgeDepths do
		local step = S.RidgeColumnWidths[layer]
		local peak = S.RidgePeakHeights[layer]
		local color = theme.ridges[layer]:Lerp(theme.skyBottom, S.RidgeHaze[layer])
		local lit = color:Lerp(WHITE, S.RidgeShade)
		local shaded = color:Lerp(BLACK, S.RidgeShade * 0.5)
		local p1, p2, p3 = rng:NextNumber(0, TAU), rng:NextNumber(0, TAU), rng:NextNumber(0, TAU)
		local scale = rng:NextNumber(55, 95)
		local x = -S.RidgeSpan
		local left = ridgeHeight(x, peak, p1, p2, p3, scale)
		while x < width + S.RidgeSpan do
			local right = ridgeHeight(x + step, peak, p1, p2, p3, scale)
			local low, high = math.min(left, right), math.max(left, right)
			local centerX = x + step / 2
			local body = Vector3.new(step + 0.1, low - bottom, S.RidgeThickness)
			makePart(body, color, world(centerX, (low + bottom) / 2, -depth), parent)
			if high - low > 0.05 then
				local rising = right > left
				local facing = CFrame.Angles(0, if rising then math.pi / 2 else -math.pi / 2, 0)
				makeWedge(
					Vector3.new(S.RidgeThickness, high - low, step + 0.1),
					if rising then lit else shaded,
					CFrame.new(world(centerX, (low + high) / 2, -depth)) * facing,
					parent
				)
			end
			left = right
			x += step
		end
	end
end

local function buildClouds(parent: Instance, theme: SceneryConfig.Theme, rng: Random)
	local width = Terrain.Width()
	local shade = theme.cloud:Lerp(theme.skyMid, 0.3)
	local blobSpecs = {
		{ offset = Vector3.new(0, -4, -1), size = Vector3.new(46, 7, 9), shaded = true },
		{ offset = Vector3.new(0, 0, 0), size = Vector3.new(36, 16, 10), shaded = false },
		{ offset = Vector3.new(-16, -2, 0.5), size = Vector3.new(24, 12, 8), shaded = false },
		{ offset = Vector3.new(15, -1, 0.5), size = Vector3.new(26, 13, 8), shaded = false },
		{ offset = Vector3.new(-4, 6, -0.5), size = Vector3.new(20, 15, 8), shaded = false },
	}
	for _ = 1, S.CloudCount do
		local scale = rng:NextNumber(0.7, 1.5)
		local cloud: Cloud = {
			blobs = {},
			x = rng:NextNumber(-S.CloudWrapSpan, width + S.CloudWrapSpan),
			y = rng:NextNumber(S.CloudHeightMin, S.CloudHeightMax),
			z = -rng:NextNumber(S.CloudDepthMin, S.CloudDepthMax),
			speed = rng:NextNumber(S.CloudDriftMin, S.CloudDriftMax),
		}
		for _, spec in blobSpecs do
			local part = makeBlob(spec.size * scale, if spec.shaded then shade else theme.cloud, Vector3.zero, parent)
			part.Transparency = S.CloudTransparency
			local offset = spec.offset * Vector3.new(scale, scale, 1)
			table.insert(cloud.blobs, { part = part, dx = offset.X, dy = offset.Y, dz = offset.Z })
		end
		table.insert(clouds, cloud)
	end
end

local function placeCloud(cloud: Cloud)
	for _, blob in cloud.blobs do
		blob.part.Position = world(cloud.x + blob.dx, cloud.y + blob.dy, cloud.z + blob.dz)
	end
end

local function buildBirds(parent: Instance, theme: SceneryConfig.Theme, rng: Random)
	local color = theme.ridges[#theme.ridges]:Lerp(BLACK, 0.55)
	for _ = 1, S.BirdCount do
		local span = S.BirdWingLength * rng:NextNumber(0.8, 1.3)
		local wing = Vector3.new(span, span * 0.16, 0.3)
		table.insert(birds, {
			left = makePart(wing, color, Vector3.zero, parent),
			right = makePart(wing, color, Vector3.zero, parent),
			x = rng:NextNumber(-S.RidgeSpan, Terrain.Width() + S.RidgeSpan),
			y = rng:NextNumber(S.BirdHeightMin, S.BirdHeightMax),
			z = -rng:NextNumber(S.BirdDepthMin, S.BirdDepthMax),
			speed = rng:NextNumber(S.BirdSpeedMin, S.BirdSpeedMax) * (if rng:NextNumber() < 0.5 then -1 else 1),
			phase = rng:NextNumber(0, TAU),
			span = span,
		})
	end
end

local function placeBird(bird: Bird)
	local flap = 0.35 + 0.4 * math.sin(animateClock * S.BirdFlapSpeed + bird.phase)
	local center = CFrame.new(world(bird.x, bird.y + math.sin(animateClock + bird.phase) * 1.5, bird.z))
	bird.left.CFrame = center * CFrame.Angles(0, 0, -flap) * CFrame.new(-bird.span / 2, 0, 0)
	bird.right.CFrame = center * CFrame.Angles(0, 0, flap) * CFrame.new(bird.span / 2, 0, 0)
end

local function buildBalloons(parent: Instance, rng: Random)
	for _ = 1, S.BalloonCount do
		local color = S.BalloonColors[rng:NextInteger(1, #S.BalloonColors)]
		local stripe = S.BalloonColors[rng:NextInteger(1, #S.BalloonColors)]:Lerp(WHITE, 0.55)
		local basketColor = Color3.fromRGB(128, 88, 52)
		local rope = Vector3.new(0.12, 2.6, 0.12)
		local specs: { Rigged } = {
			{ part = makeBlob(Vector3.new(8, 9.5, 8), color, Vector3.zero, parent), offset = Vector3.zero },
			{ part = makeBlob(Vector3.new(8.3, 2.4, 8.3), stripe, Vector3.zero, parent), offset = Vector3.yAxis * 0.6 },
			{ part = makePart(Vector3.one * 1.9, basketColor, Vector3.zero, parent), offset = Vector3.new(0, -7.4, 0) },
			{ part = makePart(rope, basketColor, Vector3.zero, parent), offset = Vector3.new(-0.8, -5.5, 0) },
			{ part = makePart(rope, basketColor, Vector3.zero, parent), offset = Vector3.new(0.8, -5.5, 0) },
		}
		local flame = makeBlob(Vector3.new(0.6, 1.1, 0.6), Color3.fromRGB(255, 170, 60), Vector3.zero, parent)
		flame.Material = Enum.Material.Neon
		table.insert(specs, { part = flame, offset = Vector3.new(0, -5.2, 0) })
		table.insert(balloons, {
			parts = specs,
			flame = flame,
			x = rng:NextNumber(0, Terrain.Width()),
			y = rng:NextNumber(S.BalloonHeightMin, S.BalloonHeightMax),
			z = -S.BalloonDepth,
			phase = rng:NextNumber(0, TAU),
		})
	end
end

local function placeBalloon(balloon: Balloon)
	local center = world(balloon.x, balloon.y + math.sin(animateClock * 0.5 + balloon.phase) * 3, balloon.z)
	for _, spec in balloon.parts do
		spec.part.Position = center + spec.offset
	end
	balloon.flame.Transparency = 0.2 + 0.5 * math.abs(math.sin(animateClock * 11 + balloon.phase))
end

local function buildWater(parent: Instance, theme: SceneryConfig.Theme, rng: Random)
	local width = Terrain.Width()
	local span = width + S.RidgeSpan * 2
	local length = WATER_FRONT_Z + S.WaterBackDepth
	local water = makePart(
		Vector3.new(span, S.WaterDepth, length),
		theme.water,
		world(width / 2, S.WaterTop - S.WaterDepth / 2, WATER_FRONT_Z - length / 2),
		parent
	)
	water.Name = "Water"
	paintGradient(water, Enum.NormalId.Back, {
		ColorSequenceKeypoint.new(0, theme.water:Lerp(theme.foam, 0.25)),
		ColorSequenceKeypoint.new(0.08, theme.water),
		ColorSequenceKeypoint.new(1, theme.water:Lerp(BLACK, 0.55)),
	})

	local bedrock = makePart(
		Vector3.new(width, S.BedrockDepth, ArenaConfig.Depth),
		theme.bedrock,
		world(width / 2, S.WaterTop + S.BedrockDepth / 2, 0),
		parent
	)
	bedrock.Name = "Bedrock"

	for _ = 1, S.WaterFoamCount do
		local foamLength = rng:NextNumber(14, 40)
		local x = rng:NextNumber(-S.RidgeSpan, width + S.RidgeSpan)
		local y = S.WaterTop - rng:NextNumber(1, 9)
		local part = makePart(Vector3.new(foamLength, 0.5, 0.4), theme.foam, world(x, y, FOAM_Z), parent)
		part.Material = Enum.Material.Neon
		part.Transparency = rng:NextNumber(0.4, 0.75)
		table.insert(foams, { part = part, x = x, y = y, phase = rng:NextNumber(0, TAU) })
	end

	for _ = 1, S.WaterGlintCount do
		local position = world(
			rng:NextNumber(-S.RidgeSpan, width + S.RidgeSpan),
			S.WaterTop + 0.06,
			-rng:NextNumber(12, S.WaterBackDepth - 20)
		)
		local glint = makePart(Vector3.new(rng:NextNumber(3, 8), 0.1, 0.7), theme.foam, position, parent)
		glint.Material = Enum.Material.Neon
		table.insert(twinkles, { part = glint, base = 0.45, phase = rng:NextNumber(0, TAU) })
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
	table.insert(parts, makeBlob(Vector3.new(6, 5, 3.4) * s, leaf, base + Vector3.new(0, 6.3 * s, 0), parent))
	table.insert(
		parts,
		makeBlob(Vector3.new(4.4, 3.6, 2.8) * s, jitter(leaf, rng, 0.06), base + Vector3.new(0.6 * s, 8.8 * s, 0.3), parent)
	)
	table.insert(
		parts,
		makeBlob(Vector3.new(3.2, 2.6, 2.6) * s, leaf:Lerp(WHITE, 0.12), base + Vector3.new(-1.6 * s, 7.4 * s, 0.6), parent)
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
	local bloom = Color3.fromRGB(255, 120, 160)
	table.insert(parts, makeBall(Vector3.one * 0.9 * s, bloom, base + Vector3.new(0, 7.1, 0) * s, parent))
end

local function buildRock(parts: { Part }, base: Vector3, s: number, theme: SceneryConfig.Theme, rng: Random, parent: Instance)
	local color = jitter(theme.rock, rng, 0.06)
	local boulder = makeBlob(Vector3.new(3, 2, 2.4) * s, color, base + Vector3.new(0, 0.7 * s, 0), parent)
	boulder.CFrame = boulder.CFrame * CFrame.Angles(0, 0, rng:NextNumber(-0.3, 0.3))
	table.insert(parts, boulder)
	table.insert(
		parts,
		makeBlob(Vector3.new(1.5, 1.1, 1.4) * s, jitter(color, rng, 0.04), base + Vector3.new(2 * s, 0.3 * s, 0.4), parent)
	)
end

local builders = {
	tree = buildTree,
	pine = buildPine,
	cactus = buildCactus,
	rock = buildRock,
}

local function buildFrontTuft(parent: Instance, theme: SceneryConfig.Theme, rng: Random, flowers: { Color3 }?)
	local width = Terrain.Width()
	local x = rng:NextNumber(S.DecorEdgeMargin / 2, width - S.DecorEdgeMargin / 2)
	local baseY = Terrain.HeightAt(heights, x)
	local tall = rng:NextNumber(0.7, S.FrontDecorMaxHeight)
	local z = S.FrontDecorZ + rng:NextNumber(-0.3, 0.3)
	local bladeColor = jitter(theme.tuft, rng, 0.07)
	local blade = makePart(Vector3.new(0.35, tall, 0.3), bladeColor, world(x, baseY + tall / 2 - 0.1, z), parent)
	blade.CFrame = blade.CFrame * CFrame.Angles(0, 0, rng:NextNumber(-0.4, 0.4))
	local parts = { blade }
	if flowers and #flowers > 0 and rng:NextNumber() < S.FlowerChance then
		local color = flowers[rng:NextInteger(1, #flowers)]
		table.insert(parts, makeBall(Vector3.one * 0.6, color, world(x, baseY + tall, z + 0.2), parent))
	end
	table.insert(decor, { x = x, baseY = baseY, parts = parts })
end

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

	local flowers = S.FlowerColors[theme.name]
	for _ = 1, S.FrontDecorCount do
		buildFrontTuft(parent, theme, rng, flowers)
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

local function applyLighting(theme: SceneryConfig.Theme)
	local saved = {
		ambient = Lighting.Ambient,
		outdoor = Lighting.OutdoorAmbient,
		brightness = Lighting.Brightness,
		clockTime = Lighting.ClockTime,
		fogEnd = Lighting.FogEnd,
	}
	local atmospheres: { [Atmosphere]: number } = {}
	for _, child in Lighting:GetChildren() do
		if child:IsA("Atmosphere") then
			atmospheres[child] = child.Density
			child.Density = 0
		end
	end

	Lighting.Ambient = theme.ambient
	Lighting.OutdoorAmbient = theme.ambient
	Lighting.Brightness = S.Brightness
	Lighting.ClockTime = S.ClockTime
	Lighting.FogEnd = 100000

	local fancy = ClientSettings.Get("Graphics")
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "ArenaGrade"
	grade.Saturation = S.Saturation
	grade.Contrast = S.Contrast
	grade.TintColor = theme.sun:Lerp(WHITE, S.TintBlend)
	grade.Enabled = fancy
	grade.Parent = Lighting
	janitor:Add(grade, "Destroy")

	local bloom = Instance.new("BloomEffect")
	bloom.Name = "ArenaBloom"
	bloom.Intensity = S.BloomIntensity
	bloom.Size = S.BloomSize
	bloom.Threshold = S.BloomThreshold
	bloom.Enabled = fancy
	bloom.Parent = Lighting
	janitor:Add(bloom, "Destroy")

	janitor:Add(function()
		Lighting.Ambient = saved.ambient
		Lighting.OutdoorAmbient = saved.outdoor
		Lighting.Brightness = saved.brightness
		Lighting.ClockTime = saved.clockTime
		Lighting.FogEnd = saved.fogEnd
		for atmosphere, density in atmospheres do
			if atmosphere.Parent then
				atmosphere.Density = density
			end
		end
	end)
end

local function wrap(value: number, low: number, high: number): number
	if value > high then
		return low
	elseif value < low then
		return high
	end
	return value
end

local function animate(dt: number)
	animateClock += dt
	local width = Terrain.Width()
	for _, cloud in clouds do
		local moved = cloud.x + cloud.speed * driftDirection * driftBoost * dt
		cloud.x = wrap(moved, -S.CloudWrapSpan, width + S.CloudWrapSpan)
		placeCloud(cloud)
	end
	for _, foam in foams do
		local bob = math.sin(animateClock * S.WaterBobSpeed + foam.phase) * S.WaterBobAmplitude
		foam.part.Position = world(foam.x, foam.y + bob, FOAM_Z)
	end
	for _, twinkle in twinkles do
		local wave = 0.5 + 0.5 * math.sin(animateClock * S.StarTwinkleSpeed + twinkle.phase)
		twinkle.part.Transparency = twinkle.base + (1 - twinkle.base) * 0.7 * wave
	end
	local spin = animateClock * S.SunRaySpin
	for _, ray in sunRays do
		ray.part.CFrame = CFrame.new(sunCenter) * CFrame.Angles(0, 0, ray.angle + spin)
	end
	for _, bird in birds do
		bird.x = wrap(bird.x + bird.speed * dt, -S.RidgeSpan, width + S.RidgeSpan)
		placeBird(bird)
	end
	for _, balloon in balloons do
		local moved = balloon.x + S.BalloonDrift * driftDirection * driftBoost * dt
		balloon.x = wrap(moved, -S.RidgeSpan, width + S.RidgeSpan)
		placeBalloon(balloon)
	end
end

local function clear()
	janitor:Cleanup()
	table.clear(decor)
	table.clear(clouds)
	table.clear(foams)
	table.clear(twinkles)
	table.clear(birds)
	table.clear(balloons)
	table.clear(sunRays)
	table.clear(heights)
	sky = nil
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

	applyLighting(theme)
	buildSky(folder, theme)
	buildSun(folder, theme, rng)
	buildRidges(folder, theme, rng)
	buildClouds(folder, theme, rng)
	buildBirds(folder, theme, rng)
	buildBalloons(folder, rng)
	buildWater(folder, theme, rng)
	buildBackSlab(folder, theme)
	buildEdges(folder, theme)
	buildDecor(folder, theme, rng)
	followSky()
	animate(0)

	local accumulator = 0
	local step = 1 / S.AnimateRate
	janitor:Add(RunService.Heartbeat:Connect(function(dt: number)
		followSky()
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
