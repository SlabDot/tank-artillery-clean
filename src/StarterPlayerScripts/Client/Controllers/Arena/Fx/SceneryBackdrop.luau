--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local FxMover = require("./FxMover")
local FxQuality = require("./FxQuality")
local SceneryContext = require("./SceneryContext")
local SceneryParts = require("./SceneryParts")
local SceneryView = require("./SceneryView")

local SCENERY = SceneryConfig.Scenery
local PLANET = SCENERY.Planet
local OCEAN = SCENERY.Ocean
local ISLANDS = SCENERY.Islands
local SPRITES = SCENERY.Sprites
local LAYERED = SCENERY.Layered
local SOFTEN = LAYERED.Soften
local HAZE = LAYERED.Haze
local DEFAULT_SOURCE = Vector2.new(1920, 1080)
local RIDGE_BOTTOM = SCENERY.Ridges.Bottom
local TAU = math.pi * 2
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local NEON = Enum.Material.Neon
local FACE_CAMERA = CFrame.Angles(0, math.pi / 2, 0)
local SHEET = 1
local ISLAND_REACH = 16
local PROP_EDGE_MARGIN = 30
local PROP_SINK = 0.6
local PROP_DROP_TOLERANCE = 1
local PROP_TRIES = 6
local BOAT_REACH = 5

type Rigged = { part: BasePart, offset: CFrame }
type Floater = { rig: { Rigged }, x: number, y: number, z: number, phase: number, speed: number, reach: number }
type Cutout = { part: Part, x: number, halfWidth: number, height: number }
type Prop = { part: Part, x: number, groundY: number }
type Drifter = {
	part: Part,
	x: number,
	y: number,
	depth: number,
	speed: number,
	reach: number,
	low: number,
	high: number,
}

local SceneryBackdrop = {}

local floaters: { Floater } = {}
local glints: { { part: BasePart, x: number, phase: number } } = {}
local cutouts: { Cutout } = {}
local drifters: { Drifter } = {}
local props: { Prop } = {}
local origin = Vector3.zero
local oceanZ = 0
local wrapLow = 0
local wrapHigh = 0

local function disc(
	name: string,
	diameter: number,
	color: Color3,
	position: Vector3,
	parent: Instance,
	look: SceneryParts.Look?
): Part
	local merged: SceneryParts.Look = {
		shape = Enum.PartType.Cylinder,
		material = if look then look.material else nil,
		transparency = if look then look.transparency else nil,
	}
	local size = Vector3.new(SHEET, diameter, diameter)
	return SceneryParts.Part(name, size, color, CFrame.new(position) * FACE_CAMERA, parent, merged)
end

local function buildPlanet(context: SceneryContext.Context, folder: Folder)
	local theme, rng = context.theme, context.rng
	local diameter = PLANET.Diameter
	local x = context.width * rng:NextNumber(0.25, 0.75)
	local center = SceneryContext.World(context, x, PLANET.Height, -PLANET.Depth * context.depthScale)
	disc("Halo", diameter * 1.18, theme.accentLight, center - Vector3.new(0, 0, 2), folder, {
		material = NEON,
		transparency = 0.82,
	})
	local ring = theme.accentLight:Lerp(WHITE, 0.3)
	local tiltRing = CFrame.new(center - Vector3.new(0, 0, 1)) * CFrame.Angles(0, 0, 0.18)
	SceneryParts.Blob("RingBack", Vector3.new(diameter * 1.9, diameter * 0.3, SHEET), ring, tiltRing, folder)
	disc("Body", diameter, theme.accent, center, folder)
	local lit = center + Vector3.new(-0.08, 0.08, 0) * diameter + Vector3.new(0, 0, 0.6)
	disc("Light", diameter * 0.75, theme.accent:Lerp(theme.accentLight, 0.35), lit, folder)
	for index, height in { 0.22, -0.02, -0.26 } do
		local chord = math.sqrt(0.25 - height * height) * 2 * diameter * 0.86
		local bandAt = CFrame.new(center + Vector3.new(0, height * diameter, 1 + index * 0.1))
		local color = if index == 2 then theme.accentLight else theme.accent:Lerp(BLACK, 0.18)
		SceneryParts.Blob("Band", Vector3.new(chord, diameter * 0.07, SHEET), color, bandAt, folder)
	end
	local front = CFrame.new(center + Vector3.new(0, -diameter * 0.05, 2)) * CFrame.Angles(0, 0, 0.18)
	SceneryParts.Blob("RingFront", Vector3.new(diameter * 1.9, diameter * 0.06, SHEET), ring, front, folder)
	local moonAt = center + Vector3.new(diameter * rng:NextNumber(0.75, 1.1), diameter * 0.35, 3)
	disc("Moon", PLANET.MoonDiameter, theme.grass, moonAt, folder)
end

local function buildSea(context: SceneryContext.Context, folder: Folder)
	local theme, rng = context.theme, context.rng
	local span = context.width + SCENERY.Overhang * 2
	local height = OCEAN.Horizon - RIDGE_BOTTOM
	oceanZ = -OCEAN.Depth * context.depthScale
	local seaAt = SceneryContext.World(context, context.width / 2, RIDGE_BOTTOM + height / 2, oceanZ)
	local sea = SceneryParts.Part("Sea", Vector3.new(span, height, SHEET), theme.accent, CFrame.new(seaAt), folder)
	SceneryParts.Gradient(sea, Enum.NormalId.Back, {
		ColorSequenceKeypoint.new(0, theme.accentLight),
		ColorSequenceKeypoint.new(0.06, theme.accent:Lerp(theme.accentLight, 0.4)),
		ColorSequenceKeypoint.new(0.35, theme.accent),
		ColorSequenceKeypoint.new(1, theme.accent:Lerp(BLACK, 0.25)),
	})
	local lineAt = SceneryContext.World(context, context.width / 2, OCEAN.Horizon, oceanZ + 0.8)
	SceneryParts.Part("Horizon", Vector3.new(span, 0.8, 0.2), theme.accentLight, CFrame.new(lineAt), folder, {
		transparency = 0.2,
	})
	for _ = 1, OCEAN.Glints do
		local x = rng:NextNumber(0, context.width)
		local y = OCEAN.Horizon - rng:NextNumber(2, 22)
		local at = SceneryContext.World(context, x, y, oceanZ + 1)
		local size = Vector3.new(rng:NextNumber(3, 7), 0.4, 0.2)
		local look: SceneryParts.Look = { material = NEON, transparency = 0.4 }
		local part = SceneryParts.Part("Glint", size, WHITE, CFrame.new(at), folder, look)
		table.insert(glints, { part = part, x = x, phase = rng:NextNumber(0, TAU) })
	end
end

local function buildIsle(context: SceneryContext.Context, folder: Folder)
	local theme, rng = context.theme, context.rng
	local x = rng:NextNumber(0, context.width)
	local scale = rng:NextNumber(0.8, 1.4)
	local z = -OCEAN.Depth * context.depthScale - 2
	local shade = theme.ridges[#theme.ridges]:Lerp(theme.skyBottom, 0.35)
	local at = SceneryContext.World(context, x, OCEAN.Horizon, z)
	SceneryParts.Blob("Isle", Vector3.new(34, 12, SHEET) * scale, shade, CFrame.new(at), folder)
	if theme.decor[1] ~= "palm" then
		return
	end
	local trunkAt = CFrame.new(at + Vector3.new(2, 8, 0) * scale) * CFrame.Angles(0, 0, -0.2)
	SceneryParts.Part("Palm", Vector3.new(0.9, 9, 0.5) * scale, shade:Lerp(BLACK, 0.2), trunkAt, folder)
	for _, angle in { 0.3, -0.25, math.pi - 0.3, math.pi + 0.25 } do
		local reach = Vector3.new(math.cos(angle), math.sin(angle), 0) * 2.4
		local tip = at + (Vector3.new(3, 12.4, 0) + reach) * scale
		local frame = CFrame.new(tip) * CFrame.Angles(0, 0, angle)
		SceneryParts.Blob("Frond", Vector3.new(5.5, 1, 0.5) * scale, shade:Lerp(BLACK, 0.3), frame, folder)
	end
end

local function rig(floater: Floater, part: BasePart, offset: CFrame)
	table.insert(floater.rig, { part = part, offset = offset })
end

local function buildBoat(context: SceneryContext.Context, folder: Folder)
	local rng = context.rng
	local boat: Floater = {
		rig = {},
		x = rng:NextNumber(0, context.width),
		y = OCEAN.Horizon - 6,
		z = -OCEAN.Depth * context.depthScale + 1.5,
		phase = rng:NextNumber(0, TAU),
		speed = OCEAN.BoatSpeed * (if rng:NextNumber() < 0.5 then -1 else 1),
		reach = BOAT_REACH,
	}
	local hidden = CFrame.new(origin)
	local hull = SceneryParts.Part("Hull", Vector3.new(7, 1.4, 0.4), context.theme.trunk, hidden, folder)
	local sail = SceneryParts.Wedge("Sail", Vector3.new(0.3, 6, 4), WHITE, hidden, folder)
	rig(boat, hull, CFrame.new())
	rig(boat, sail, CFrame.new(0.6, 3.7, 0) * CFrame.Angles(0, math.pi / 2, 0))
	table.insert(floaters, boat)
end

local function buildFloatingIsland(context: SceneryContext.Context, folder: Folder)
	local theme, rng = context.theme, context.rng
	local s = rng:NextNumber(ISLANDS.ScaleMin, ISLANDS.ScaleMax)
	local island: Floater = {
		rig = {},
		x = rng:NextNumber(-SCENERY.Overhang / 2, context.width + SCENERY.Overhang / 2),
		y = rng:NextNumber(ISLANDS.HeightMin, ISLANDS.HeightMax),
		z = -rng:NextNumber(ISLANDS.DepthMin, ISLANDS.DepthMax) * context.depthScale,
		phase = rng:NextNumber(0, TAU),
		speed = 0,
		reach = ISLAND_REACH * s,
	}
	local hidden = CFrame.new(origin)
	local model = SceneryParts.Model("FloatingIsland", folder)
	local rock = SceneryParts.Blob("Rock", Vector3.new(20, 12, SHEET) * s, theme.accent, hidden, model)
	rig(island, rock, CFrame.new(0, -4 * s, 0))
	local spike = SceneryParts.Part("Spike", Vector3.new(9, 9, SHEET) * s, theme.accent:Lerp(BLACK, 0.2), hidden, model)
	rig(island, spike, CFrame.new(0, -8 * s, -0.2) * CFrame.Angles(0, 0, math.pi / 4))
	local top = SceneryParts.Blob("Grass", Vector3.new(23, 4, SHEET) * s, theme.accentLight, hidden, model)
	rig(island, top, CFrame.new(0, 0, 0.2))
	local trunk = SceneryParts.Part("Trunk", Vector3.new(0.8, 3.4, 0.3) * s, theme.trunk, hidden, model)
	rig(island, trunk, CFrame.new(-4 * s, 2.4 * s, 0.1))
	local canopy = theme.leaf[rng:NextInteger(1, #theme.leaf)]
	local crown = SceneryParts.Blob("Canopy", Vector3.new(5, 4, SHEET) * s, canopy, hidden, model)
	rig(island, crown, CFrame.new(-4 * s, 5 * s, 0.3))
	if rng:NextNumber() < 0.5 then
		local fall = SceneryParts.Part("Waterfall", Vector3.new(1.6, 14, 0.2) * s, WHITE, hidden, model, {
			transparency = 0.45,
		})
		rig(island, fall, CFrame.new(7 * s, -7 * s, 0.4))
	end
	table.insert(floaters, island)
end

-- Places one tile of an image whose whole source frame spans `frame` (left, top, width, height in arena studs).
local function buildTile(
	context: SceneryContext.Context,
	folder: Folder,
	name: string,
	tile: { Image: string, Rect: { number } },
	source: Vector2,
	frame: { number },
	depth: number
): Part
	local left, top, width, height = frame[1], frame[2], frame[3], frame[4]
	local x0, y0, x1, y1 = tile.Rect[1], tile.Rect[2], tile.Rect[3], tile.Rect[4]
	local size = Vector2.new((x1 - x0) / source.X * width, (y1 - y0) / source.Y * height)
	local x = left + (x0 + x1) / 2 / source.X * width
	local y = top - (y0 + y1) / 2 / source.Y * height
	local at = CFrame.new(SceneryContext.World(context, x, y, -depth * context.depthScale))
	return SceneryParts.Image(name, size, ImagesConfig.Backdrop(tile.Image), at, folder)
end

-- The art is framed for the base map; a wider map lets the camera pan and zoom further, so the art grows to match.
local function extraWidth(context: SceneryContext.Context): number
	return math.max(0, context.width - ArenaConfig.Columns * ArenaConfig.ColumnWidth)
end

local function buildSpriteSea(context: SceneryContext.Context, folder: Folder)
	local sea = SPRITES.Sea
	local width = sea.Width
	local height = width * sea.Source.Y / sea.Source.X
	local top = sea.Horizon + height * sea.HorizonAt
	local stretched = width + extraWidth(context)
	local frame = { context.width / 2 - stretched / 2, top, stretched, height }
	for index, tile in sea.Tiles do
		buildTile(context, folder, `SeaArt_{index}`, tile, sea.Source, frame, sea.Depth)
	end

	-- Plain sea of the image's own edge colour fills everything the image does not reach.
	local span = context.width + SCENERY.Overhang * 2
	local fill = sea.Horizon - sea.Bottom
	local fillZ = -sea.Depth * context.depthScale - 1
	local fillAt = SceneryContext.World(context, context.width / 2, sea.Bottom + fill / 2, fillZ)
	local color = context.theme.accent
	local plain = SceneryParts.Part("Sea", Vector3.new(span, fill, SHEET), color, CFrame.new(fillAt), folder)
	SceneryParts.Gradient(plain, Enum.NormalId.Back, {
		ColorSequenceKeypoint.new(0, color),
		ColorSequenceKeypoint.new(1, color),
	})
end

-- Roblox has no blur for images, so copies of the tile are laid in a ring around it. Copy k is drawn at
-- 1 / (k + 1) opacity over the ones before, which leaves every sample with the same weight: a box blur.
local function soften(part: Part, radius: number, taps: number)
	local gui = part:FindFirstChild("Art")
	local label = gui and gui:FindFirstChildOfClass("ImageLabel")
	if not label or radius <= 0 then
		return
	end
	for tap = 1, taps do
		local turn = TAU * tap / taps
		local copy = label:Clone()
		copy.Position = UDim2.fromOffset(math.cos(turn) * radius, math.sin(turn) * radius)
		copy.ImageTransparency = tap / (tap + 1)
		copy.ZIndex = label.ZIndex + tap
		copy.Parent = gui
	end
end

local function buildHaze(context: SceneryContext.Context, folder: Folder)
	local size = SCENERY.Sky.Size
	local hazeZ = -HAZE.Depth * context.depthScale
	local at = CFrame.new(SceneryContext.World(context, context.width / 2, LAYERED.PivotY, hazeZ))
	local part = SceneryParts.Part("Haze", Vector3.new(size.X, size.Y, 0.2), WHITE, at, folder, { transparency = 1 })
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.LightInfluence = 0
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(64, 64)
	local veil = Instance.new("Frame")
	veil.BorderSizePixel = 0
	veil.Size = UDim2.fromScale(1, 1)
	veil.BackgroundColor3 = context.theme.skyBottom
	veil.BackgroundTransparency = HAZE.Transparency
	veil.Parent = gui
	gui.Parent = part
end

local function buildLayers(context: SceneryContext.Context, folder: Folder, set: SceneryConfig.LayerSet)
	local source = set.Source or DEFAULT_SOURCE
	local extra = extraWidth(context)
	local bottom = LAYERED.FrameBottom + (set.Offset or 0)
	local deepest = 0
	for _, layer in set.Layers do
		deepest = math.max(deepest, layer.Depth)
	end
	local taps = FxQuality.Count(context.quality, SOFTEN.Taps)
	for index, layer in set.Layers do
		local scale = (LAYERED.EyeDistance + layer.Depth) / LAYERED.EyeDistance
		local baseWidth = LAYERED.FrameWidth * scale
		-- Grown evenly from its bottom edge, so the art keeps its shape and its foot stays where it was tuned.
		local width = baseWidth + extra
		local height = width / LAYERED.FrameAspect
		local top = LAYERED.PivotY + (bottom - LAYERED.PivotY) * scale + height
		local frame = { context.width / 2 - width / 2, top, width, height }
		local part = buildTile(context, folder, `Layer_{index}`, layer, source, frame, layer.Depth)
		soften(part, SOFTEN.Pixels * layer.Depth / deepest, taps)
	end
	buildHaze(context, folder)
end

local function groundUnder(heights: Terrain.Heights, cutout: Cutout): number
	local low = math.huge
	for x = cutout.x - cutout.halfWidth, cutout.x + cutout.halfWidth, ArenaConfig.ColumnWidth do
		low = math.min(low, Terrain.HeightAt(heights, x))
	end
	return low
end

local function settleCutout(heights: Terrain.Heights, cutout: Cutout)
	local base = groundUnder(heights, cutout) - SPRITES.CutoutSink
	cutout.part.Position = origin + Vector3.new(cutout.x, base + cutout.height / 2, SPRITES.CutoutZ)
end

local function buildCutouts(
	context: SceneryContext.Context,
	folder: Folder,
	heights: Terrain.Heights,
	specs: { SceneryConfig.Cutout }
)
	for _, spec in specs do
		local size = Vector2.new(spec.Width, spec.Width / spec.Aspect)
		local image = ImagesConfig.Backdrop(spec.Image)
		local part = SceneryParts.Image(spec.Image, size, image, CFrame.new(context.origin), folder)
		local x = if spec.X < 0 then context.width + spec.X else spec.X
		local cutout: Cutout = { part = part, x = x, halfWidth = size.X / 2, height = size.Y }
		settleCutout(heights, cutout)
		table.insert(cutouts, cutout)
	end
end

local function buildProps(
	context: SceneryContext.Context,
	folder: Folder,
	heights: Terrain.Heights,
	spec: SceneryConfig.PropScatter
)
	local rng = context.rng
	local placed: { number } = {}
	for _ = 1, FxQuality.Count(context.quality, spec.Count) * PROP_TRIES do
		if #placed >= FxQuality.Count(context.quality, spec.Count) then
			break
		end
		local x = rng:NextNumber(PROP_EDGE_MARGIN, context.width - PROP_EDGE_MARGIN)
		local clear = true
		for _, other in placed do
			if math.abs(other - x) < spec.MinGap then
				clear = false
				break
			end
		end
		if clear then
			table.insert(placed, x)
			local art = spec.Images[rng:NextInteger(1, #spec.Images)]
			local width = art.Width * rng:NextNumber(spec.ScaleMin, spec.ScaleMax)
			local size = Vector2.new(width, width / art.Aspect)
			local groundY = math.min(
				Terrain.HeightAt(heights, x - width * 0.35),
				Terrain.HeightAt(heights, x),
				Terrain.HeightAt(heights, x + width * 0.35)
			)
			local z = rng:NextNumber(spec.ZMin, spec.ZMax)
			local at = CFrame.new(origin + Vector3.new(x, groundY - PROP_SINK + size.Y / 2, z))
			local part = SceneryParts.Image("Prop", size, ImagesConfig.Backdrop(art.Image), at, folder)
			table.insert(props, { part = part, x = x, groundY = groundY })
		end
	end
end

local function placeDrifter(drifter: Drifter)
	FxMover.Queue(drifter.part, CFrame.new(origin + Vector3.new(drifter.x, drifter.y, -drifter.depth)))
end

local function buildDrifters(context: SceneryContext.Context, folder: Folder, spec: SceneryConfig.CloudDrift)
	local rng = context.rng
	for _ = 1, FxQuality.Count(context.quality, spec.Count) do
		local art = spec.Images[rng:NextInteger(1, #spec.Images)]
		local depth = rng:NextNumber(spec.DepthMin, spec.DepthMax)
		local scale = (LAYERED.EyeDistance + depth) / LAYERED.EyeDistance
		local width = rng:NextNumber(spec.WidthMin, spec.WidthMax) * scale
		local size = Vector2.new(width, width / art.Aspect)
		local spread = SCENERY.Overhang + depth * 0.5
		local part = SceneryParts.Image("Cloud", size, ImagesConfig.Backdrop(art.Image), CFrame.new(origin), folder)
		local drifter: Drifter = {
			part = part,
			x = rng:NextNumber(-spread, context.width + spread),
			y = LAYERED.PivotY + (rng:NextNumber(spec.HeightMin, spec.HeightMax) - LAYERED.PivotY) * scale,
			depth = depth * context.depthScale,
			speed = rng:NextNumber(spec.SpeedMin, spec.SpeedMax),
			reach = width / 2,
			low = -spread,
			high = context.width + spread,
		}
		placeDrifter(drifter)
		table.insert(drifters, drifter)
	end
end

local function place(floater: Floater, clock: number)
	local bob = math.sin(clock * ISLANDS.BobSpeed + floater.phase) * ISLANDS.Bob
	local center = CFrame.new(origin + Vector3.new(floater.x, floater.y + bob, floater.z))
	for _, piece in floater.rig do
		FxMover.Queue(piece.part, center * piece.offset)
	end
end

function SceneryBackdrop.Build(context: SceneryContext.Context, heights: Terrain.Heights)
	origin = context.origin
	wrapLow, wrapHigh = -SCENERY.Overhang, context.width + SCENERY.Overhang
	local kind = context.theme.backdrop
	local folder = SceneryParts.Folder("Backdrop", context.root)
	if kind == "space" then
		buildPlanet(context, folder)
	elseif kind == "ocean" then
		buildSea(context, folder)
		for _ = 1, OCEAN.Islands do
			buildIsle(context, folder)
		end
		buildBoat(context, folder)
	elseif kind == "sprites" then
		buildSpriteSea(context, folder)
		buildCutouts(context, folder, heights, SPRITES.Cutouts)
	elseif kind == "layers" then
		local set = SceneryConfig.LayerSets[context.theme.layers or ""]
		if set then
			buildLayers(context, folder, set)
			buildCutouts(context, folder, heights, set.Cutouts or {})
			if set.Clouds then
				buildDrifters(context, folder, set.Clouds)
			end
			if set.Props then
				buildProps(context, folder, heights, set.Props)
			end
		end
	elseif kind == "islands" then
		for _ = 1, ISLANDS.Count do
			buildFloatingIsland(context, folder)
		end
	end
	for _, floater in floaters do
		place(floater, 0)
	end
end

-- Cutouts are never blown away; after a crater they drop to stand on the new ground. A prop whose ground
-- was dug out from under it is removed.
function SceneryBackdrop.Settle(heights: Terrain.Heights)
	for _, cutout in cutouts do
		settleCutout(heights, cutout)
	end
	for index = #props, 1, -1 do
		local prop = props[index]
		if Terrain.HeightAt(heights, prop.x) < prop.groundY - PROP_DROP_TOLERANCE then
			prop.part:Destroy()
			table.remove(props, index)
		end
	end
end

function SceneryBackdrop.Step(clock: number, dt: number, drift: number)
	for _, drifter in drifters do
		local before = drifter.x
		drifter.x = SceneryContext.Wrap(drifter.x + drifter.speed * drift * dt, drifter.low, drifter.high)
		local z = -drifter.depth
		if SceneryView.Sees(drifter.x, z, drifter.reach) or SceneryView.Sees(before, z, drifter.reach) then
			placeDrifter(drifter)
		end
	end
	for _, floater in floaters do
		local before = floater.x
		if floater.speed ~= 0 then
			floater.x = SceneryContext.Wrap(floater.x + floater.speed * dt, wrapLow, wrapHigh)
		end
		local reach = floater.reach
		if SceneryView.Sees(floater.x, floater.z, reach) or SceneryView.Sees(before, floater.z, reach) then
			place(floater, clock)
		end
	end
	for _, glint in glints do
		if SceneryView.Sees(glint.x, oceanZ, 0) then
			glint.part.Transparency = 0.35 + 0.6 * (0.5 + 0.5 * math.sin(clock * 1.7 + glint.phase))
		end
	end
end

function SceneryBackdrop.Clear()
	table.clear(floaters)
	table.clear(glints)
	table.clear(cutouts)
	table.clear(drifters)
	table.clear(props)
end

return SceneryBackdrop
