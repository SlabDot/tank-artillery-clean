--!strict
local AssetService = game:GetService("AssetService")

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../Fx/ArenaScale")
local ArenaContext = require("./ArenaContext")

local MESH = SceneryConfig.Scenery.Ground.Mesh
local GROUND_Z = 4.7
local NORMAL_RUN = 0.5
local BOUNDS_TOP = ArenaConfig.MaxHeight + 8
local BOUNDS_PAD = 4
local FAN_SEGMENTS = 10
local MIN_FAN_SEGMENTS = 5
-- Scallops (and their rims) get this many triangles at most, under the engine's 20,000 per mesh; on the widest maps
-- they are drawn with fewer sides to fit.
local FAN_BUDGET = 19000
local TUFT_SINK = 0.12
local DECOR_REACH = 1
local DECOR_SEED = 4117
local FRONT = Vector3.new(0, 0, 1)
-- Just inside the art strip's last row: textures wrap, so v = 1 would bleed the strip's top row in.
local UV_EDGE = 0.995
-- Below the art strip the ground reads one texel of its last row: stretching that whole row down drew it as streaks.
local DEEP_UV = Vector2.new(0.5, UV_EDGE)
-- Layers share one mesh, so they are stacked a hair apart toward the camera instead of in separate parts.
local DEPTH = { dirt = 0, crust = 0.02, rim = 0.03, scallop = 0.04, grass = 0.05, tuft = 0.06 }
local MESH_NAMES = { "Dirt", "Crust", "Scallops", "Rims", "Grass" }

-- The engine caps one editable mesh at 20,000 triangles, so the ground is five meshes: dirt, the crater crust, grass
-- with its tufts, the scallops under the grass, and the scallops' rims. Each band costs two triangles per column, and
-- the widest map (ArenaConfig MaxColumns) has 2,000, so dirt and crust together would pass the cap on a ground with
-- strata.
type Fan = { mesh: EditableMesh, x: number, radius: number, centre: number, ring: { number } }
type Blade = { lean: number, height: number, width: number, corners: { number } }
type Tuft = { x: number, blades: { Blade } }

local GroundMesh = {}

local log = Log.new("GroundMesh")
local style: SceneryConfig.VectorGround? = nil
local meshes: { [string]: EditableMesh } = {}
local xs: { number } = {}
local dirtRows: { { number } } = {}
local dirtUVs: { { number } } = {}
local crustMesh: EditableMesh? = nil
local crustRows: { { number } } = {}
local grassRows: { { number } } = {}
local rims: { Fan } = {}
local scallops: { Fan } = {}
local tufts: { Tuft } = {}
local dug: { [number]: boolean } = {}
local seen: { number } = {}
local built: { number } = {}
local centre = Vector2.zero
local shown = 0

local function surface(x: number): Vector2
	return Vector2.new(x, Terrain.HeightAt(ArenaContext.baseHeights, x))
end

local function normalAt(x: number): Vector2
	local direction = surface(x + NORMAL_RUN) - surface(x - NORMAL_RUN)
	local along = if direction.Magnitude > 1e-6 then direction.Unit else Vector2.xAxis
	return Vector2.new(-along.Y, along.X)
end

local function dugAt(x: number): boolean
	return dug[Terrain.ColumnOf(ArenaContext.baseHeights, x)] == true
end

-- How near a spot is to dug ground: 1 on it, easing to 0 at MESH.Spill studs away. Grass thins out and the crater
-- crust thins in by it, so a crater's edge is a soft taper rather than a cut.
local function heatAt(x: number): number
	if dugAt(x) then
		return 1
	end
	local nearest = math.huge
	local heights = ArenaContext.baseHeights
	for column = Terrain.ColumnOf(heights, x - MESH.Spill), Terrain.ColumnOf(heights, x + MESH.Spill) do
		if dug[column] then
			nearest = math.min(nearest, math.abs(Terrain.ColumnCenter(column) - x))
		end
	end
	if nearest == math.huge then
		return 0
	end
	local t = math.clamp(1 - nearest / MESH.Spill, 0, 1)
	return t * t * (3 - 2 * t)
end

local function grassAt(x: number): number
	return if dugAt(x) then 0 else 1 - heatAt(x)
end

local function stratumAt(stratum: { Base: number, Waves: { { number } } }, x: number): number
	local y = stratum.Base
	for _, wave in stratum.Waves do
		y += wave[2] * math.sin(x / wave[1] * math.pi * 2 + wave[3])
	end
	return y
end

local function toLocal(at: Vector2, layer: number): Vector3
	return Vector3.new(at.X - centre.X, at.Y - centre.Y, layer)
end

-- Corners go counter-clockwise as seen by the camera, the winding the engine treats as the front.
local function addTriangle(
	m: EditableMesh,
	a: number,
	b: number,
	c: number,
	color: number,
	normal: number,
	uvs: { number }?
)
	local face = m:AddTriangle(a, b, c)
	m:SetFaceColors(face, { color, color, color })
	m:SetFaceNormals(face, { normal, normal, normal })
	if uvs then
		m:SetFaceUVs(face, uvs)
	end
end

local function addVertices(m: EditableMesh, count: number): { number }
	local ids = table.create(count, 0)
	for index = 1, count do
		ids[index] = m:AddVertex(Vector3.zero)
	end
	return ids
end

-- A row is one vertex per sample along a boundary; a band is the quads between two rows.
local function addBand(
	m: EditableMesh,
	top: { number },
	under: { number },
	color: number,
	normal: number,
	topUV: { number }?,
	underUV: { number }?
)
	for index = 1, #top - 1 do
		local first = if topUV and underUV then { topUV[index], underUV[index], topUV[index + 1] } else nil
		local second = if topUV and underUV then { topUV[index + 1], underUV[index], underUV[index + 1] } else nil
		addTriangle(m, top[index], under[index], top[index + 1], color, normal, first)
		addTriangle(m, top[index + 1], under[index], under[index + 1], color, normal, second)
	end
end

local function addFan(m: EditableMesh, x: number, radius: number, color: number, normal: number, sides: number): Fan
	local fan: Fan = { mesh = m, x = x, radius = radius, centre = m:AddVertex(Vector3.zero), ring = addVertices(m, sides) }
	for index = 1, sides do
		addTriangle(m, fan.centre, fan.ring[index], fan.ring[index % sides + 1], color, normal)
	end
	return fan
end

local function setVertex(m: EditableMesh, id: number, at: Vector2, layer: number)
	m:SetPosition(id, toLocal(at, layer))
end

-- Scallops hang from the bottom of the grass; they shrink with the grass near craters and vanish on dug ground.
local function placeFan(fan: Fan, extra: number, layer: number)
	local spec = (style :: SceneryConfig.VectorGround).Grass
	local g = grassAt(fan.x)
	local p, n = surface(fan.x), normalAt(fan.x)
	local hub = p - n * spec.Depth * g
	local radius = (fan.radius + extra) * g
	local m = fan.mesh
	setVertex(m, fan.centre, hub, layer)
	for index, id in fan.ring do
		local angle = (index - 1) / #fan.ring * math.pi * 2
		setVertex(m, id, hub + Vector2.new(math.cos(angle), math.sin(angle)) * radius, layer)
	end
end

local function placeTuft(tuft: Tuft)
	local g = grassAt(tuft.x)
	local p, n = surface(tuft.x), normalAt(tuft.x)
	local along = Vector2.new(n.Y, -n.X)
	local base = p - n * TUFT_SINK
	for _, blade in tuft.blades do
		local lean = n * math.cos(blade.lean) + along * math.sin(blade.lean)
		local foot = base + along * math.sin(blade.lean) * blade.width
		setVertex(meshes.Grass, blade.corners[1], foot - along * blade.width * g, DEPTH.tuft)
		setVertex(meshes.Grass, blade.corners[2], foot + along * blade.width * g, DEPTH.tuft)
		setVertex(meshes.Grass, blade.corners[3], foot + lean * blade.height * g, DEPTH.tuft)
	end
end

-- Moves every vertex whose sample, scallop or tuft lies between lowX and highX to fit the current ground.
local function place(lowX: number, highX: number)
	local spec = style :: SceneryConfig.VectorGround
	local grass, crust = spec.Grass, spec.Crust
	local dirtMesh, grassMesh = meshes.Dirt, meshes.Grass
	for index, x in xs do
		if x >= lowX and x <= highX then
			local p, n = surface(x), normalAt(x)
			setVertex(dirtMesh, dirtRows[1][index], p, DEPTH.dirt)
			local texture = spec.Texture
			if texture then
				-- The strip stays pinned to the ground as built, so a crater cuts into it instead of dragging it down.
				local was = Terrain.HeightAt(built, x)
				local u = x / texture.Period
				local floor = math.max(math.min(was - texture.Depth, p.Y), spec.Bottom)
				dirtMesh:SetUV(dirtUVs[1][index], Vector2.new(u, math.clamp((was - p.Y) / texture.Depth, 0, UV_EDGE)))
				setVertex(dirtMesh, dirtRows[2][index], Vector2.new(x, floor), DEPTH.dirt)
				dirtMesh:SetUV(dirtUVs[2][index], Vector2.new(u, UV_EDGE))
				dirtMesh:SetUV(dirtUVs[3][index], DEEP_UV)
				dirtMesh:SetUV(dirtUVs[4][index], DEEP_UV)
			else
				for depth, stratum in spec.Strata do
					local floor = Vector2.new(x, math.min(p.Y, stratumAt(stratum, x)))
					setVertex(dirtMesh, dirtRows[depth + 1][index], floor, DEPTH.dirt)
				end
			end
			setVertex(dirtMesh, dirtRows[#dirtRows][index], Vector2.new(x, spec.Bottom), DEPTH.dirt)

			local heat = heatAt(x)
			local crustTarget = crustMesh :: EditableMesh
			setVertex(crustTarget, crustRows[1][index], p + n * grass.Lift * heat, DEPTH.crust)
			setVertex(crustTarget, crustRows[2][index], p - n * crust.BurntDepth * heat, DEPTH.crust)
			setVertex(crustTarget, crustRows[3][index], p - n * crust.Depth * heat, DEPTH.crust)

			local g = grassAt(x)
			setVertex(grassMesh, grassRows[1][index], p + n * grass.Lift * g, DEPTH.grass)
			setVertex(grassMesh, grassRows[2][index], p - n * grass.HighlightDepth * g, DEPTH.grass)
			setVertex(grassMesh, grassRows[3][index], p - n * grass.BodyDepth * g, DEPTH.grass)
			setVertex(grassMesh, grassRows[4][index], p - n * grass.Depth * g, DEPTH.grass)
		end
	end
	for _, fan in rims do
		if fan.x >= lowX - DECOR_REACH and fan.x <= highX + DECOR_REACH then
			placeFan(fan, grass.RimWidth, DEPTH.rim)
		end
	end
	for _, fan in scallops do
		if fan.x >= lowX - DECOR_REACH and fan.x <= highX + DECOR_REACH then
			placeFan(fan, 0, DEPTH.scallop)
		end
	end
	for _, tuft in tufts do
		if tuft.x >= lowX - DECOR_REACH and tuft.x <= highX + DECOR_REACH then
			placeTuft(tuft)
		end
	end
end

-- Where every ground mesh's pinned box is centred.
local function placeOf(): Vector3
	return ArenaContext.origin + Vector3.new(centre.X, centre.Y, GROUND_Z + DEPTH.tuft / 2)
end

-- Pins a mesh's bounds, and so its part's size and place, however the ground changes; every mesh pins the same
-- box so their parts line up.
local function pin(m: EditableMesh, spec: SceneryConfig.VectorGround)
	local width = Terrain.Width(ArenaContext.baseHeights)
	local low = m:AddVertex(toLocal(Vector2.new(-BOUNDS_PAD, spec.Bottom), 0))
	local high = m:AddVertex(toLocal(Vector2.new(width + BOUNDS_PAD, BOUNDS_TOP), DEPTH.tuft))
	m:AddTriangle(low, high, high)
end

local function build(spec: SceneryConfig.VectorGround)
	local width = Terrain.Width(ArenaContext.baseHeights)
	xs = { 0 }
	for column = 1, #ArenaContext.baseHeights do
		table.insert(xs, Terrain.ColumnCenter(column))
	end
	table.insert(xs, width)

	local dirtMesh, grassMesh, fanMesh = meshes.Dirt, meshes.Grass, meshes.Scallops
	for _, m in meshes do
		pin(m, spec)
	end
	local function color(m: EditableMesh, c: Color3): number
		return m:AddColor(c, 1)
	end

	local dirtNormal = dirtMesh:AddNormal(FRONT)
	dirtRows = {}
	if spec.Texture then
		dirtUVs = {}
		for row = 1, 4 do
			if row <= 3 then
				table.insert(dirtRows, addVertices(dirtMesh, #xs))
			end
			local uvs = table.create(#xs, 0)
			for index = 1, #xs do
				uvs[index] = dirtMesh:AddUV(Vector2.zero)
			end
			table.insert(dirtUVs, uvs)
		end
		local white = color(dirtMesh, Color3.new(1, 1, 1))
		addBand(dirtMesh, dirtRows[1], dirtRows[2], white, dirtNormal, dirtUVs[1], dirtUVs[2])
		-- The deep band has its own top UVs (row 4), so it can read one flat texel while the strip above keeps its art.
		addBand(dirtMesh, dirtRows[2], dirtRows[3], white, dirtNormal, dirtUVs[4], dirtUVs[3])
	else
		for _ = 1, #spec.Strata + 2 do
			table.insert(dirtRows, addVertices(dirtMesh, #xs))
		end
		addBand(dirtMesh, dirtRows[1], dirtRows[2], color(dirtMesh, spec.Dirt), dirtNormal)
		for depth, stratum in spec.Strata do
			addBand(dirtMesh, dirtRows[depth + 1], dirtRows[depth + 2], color(dirtMesh, stratum.Color), dirtNormal)
		end
	end
	-- Its own mesh: on a textured ground the dirt's art would tint it too.
	local crustTarget = meshes.Crust
	crustMesh = crustTarget
	local crustNormal = crustTarget:AddNormal(FRONT)
	crustRows = { addVertices(crustTarget, #xs), addVertices(crustTarget, #xs), addVertices(crustTarget, #xs) }
	addBand(crustTarget, crustRows[1], crustRows[2], color(crustTarget, spec.Crust.Burnt), crustNormal)
	addBand(crustTarget, crustRows[2], crustRows[3], color(crustTarget, spec.Crust.Scorched), crustNormal)

	local grass = spec.Grass
	local grassNormal = grassMesh:AddNormal(FRONT)
	grassRows = {}
	for _ = 1, 4 do
		table.insert(grassRows, addVertices(grassMesh, #xs))
	end
	addBand(grassMesh, grassRows[1], grassRows[2], color(grassMesh, grass.Highlight), grassNormal)
	addBand(grassMesh, grassRows[2], grassRows[3], color(grassMesh, grass.Body), grassNormal)
	addBand(grassMesh, grassRows[3], grassRows[4], color(grassMesh, grass.Shade), grassNormal)

	-- Decoration is laid out from a fixed seed so every client draws the same scallops and tufts.
	local rng = Random.new(DECOR_SEED)
	local rimMesh = meshes.Rims
	local fanNormal, rimNormal = fanMesh:AddNormal(FRONT), rimMesh:AddNormal(FRONT)
	local rimColor, scallopColor = color(rimMesh, grass.Rim), color(fanMesh, grass.Scallop)
	rims, scallops = {}, {}
	local spots: { { x: number, radius: number } } = {}
	local x = 0
	while x < width do
		local radius = rng:NextNumber(grass.ScallopRadius.Min, grass.ScallopRadius.Max)
		table.insert(spots, { x = x, radius = radius })
		x += radius * rng:NextNumber(grass.ScallopSpacing.Min, grass.ScallopSpacing.Max)
	end
	local sides = math.clamp(math.floor(FAN_BUDGET / math.max(#spots, 1)), MIN_FAN_SEGMENTS, FAN_SEGMENTS)
	for _, spot in spots do
		table.insert(rims, addFan(rimMesh, spot.x, spot.radius, rimColor, rimNormal, sides))
		table.insert(scallops, addFan(fanMesh, spot.x, spot.radius, scallopColor, fanNormal, sides))
	end

	local tuftSpec = spec.Tufts
	local light, dark = color(grassMesh, tuftSpec.Light), color(grassMesh, tuftSpec.Dark)
	tufts = {}
	x = rng:NextNumber(0, tuftSpec.Spacing.Max)
	while x < width do
		local tuft: Tuft = { x = x, blades = {} }
		local count = rng:NextInteger(math.floor(tuftSpec.Blades.Min), math.floor(tuftSpec.Blades.Max))
		local height = rng:NextNumber(tuftSpec.Height.Min, tuftSpec.Height.Max)
		for blade = 1, count do
			local corners = addVertices(grassMesh, 3)
			addTriangle(grassMesh, corners[1], corners[2], corners[3], if blade % 2 == 0 then dark else light, grassNormal)
			table.insert(tuft.blades, {
				lean = (blade - (count + 1) / 2) / count * 1.3,
				height = height * rng:NextNumber(0.75, 1.05),
				width = height * 0.16,
				corners = corners,
			})
		end
		table.insert(tufts, tuft)
		x += rng:NextNumber(tuftSpec.Spacing.Min, tuftSpec.Spacing.Max)
	end
	place(-math.huge, math.huge)
end

local function swap(old: EditableMesh, new: EditableMesh)
	for name, m in meshes do
		if m == old then
			meshes[name] = new
		end
	end
	if crustMesh == old then
		crustMesh = new
	end
	for _, list in { rims, scallops } do
		for _, fan in list do
			if fan.mesh == old then
				fan.mesh = new
			end
		end
	end
	old:Destroy()
end

-- A copy of `m` that cannot grow; its vertices keep their ids and can still be moved. The client's editable memory
-- budget charges every growable mesh as a full 20,000-triangle one (about 8 fit) but a fixed-size copy only for what
-- it holds, so finished meshes are frozen. Nil when the engine refuses. Yields.
function GroundMesh.Freeze(m: EditableMesh): EditableMesh?
	local ok, frozen = pcall(function()
		return AssetService:CreateEditableMeshAsync(Content.fromObject(m), { FixedSize = true })
	end)
	return if ok and frozen then frozen else nil
end

function GroundMesh.Wanted(theme: SceneryConfig.Theme): boolean
	return MESH.Enabled and theme.vector ~= nil and SceneryConfig.VectorGrounds[theme.vector] ~= nil
end

function GroundMesh.Bottom(theme: SceneryConfig.Theme): number
	return SceneryConfig.VectorGrounds[theme.vector :: string].Bottom
end

-- Builds the ground as one flat-coloured mesh. Returns false and why, leaving nothing behind, when the engine
-- refuses an editable mesh (a published game without the Mesh & Image APIs, or no memory budget left), so the
-- caller can build the part ground instead.
function GroundMesh.Build(container: Instance, theme: SceneryConfig.Theme): (boolean, string?)
	GroundMesh.Reset()
	local spec = SceneryConfig.VectorGrounds[theme.vector or ""]
	if not spec then
		return false, "theme has no vector ground"
	end
	for _, name in MESH_NAMES do
		local ok, created = pcall(function()
			return AssetService:CreateEditableMesh()
		end)
		if not ok or not created then
			GroundMesh.Reset()
			return false, `editable mesh {name} refused: {tostring(created)}`
		end
		meshes[name] = created
	end
	style = spec
	centre = Vector2.new(Terrain.Width(ArenaContext.baseHeights) / 2, (spec.Bottom + BOUNDS_TOP) / 2)
	-- Measured from the skyline, so a cave floor reads as dug ground once Build marks it.
	seen = table.clone(ArenaContext.heights)
	built = table.clone(ArenaContext.baseHeights)
	build(spec)
	log:Info("built vector ground: %d samples, %d scallops, %d tufts", #xs, #scallops, #tufts)
	local folder = Instance.new("Folder")
	folder.Name = "GroundMesh"
	folder.Parent = container
	for name, growable in meshes do
		task.spawn(function()
			local m = growable
			local frozen = GroundMesh.Freeze(growable)
			if frozen and meshes[name] == growable then
				swap(growable, frozen)
				m = frozen
				-- A blast may have moved the growable mesh while it was being copied.
				place(-math.huge, math.huge)
			elseif frozen then
				frozen:Destroy()
				return
			end
			local made, part = pcall(function()
				return AssetService:CreateMeshPartAsync(Content.fromObject(m))
			end)
			if not made or not part then
				log:Warn("ground mesh part %s failed: %s", name, tostring(part))
				return
			end
			if not folder.Parent then
				part:Destroy()
				return
			end
			part.Name = name
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Material = Enum.Material.SmoothPlastic
			part.Color = Color3.new(1, 1, 1)
			if name == "Dirt" and spec.Texture then
				part.TextureContent = Content.fromUri(ImagesConfig.Backdrop(spec.Texture.Image))
			end
			part.Size = ArenaScale.Vector(part.Size)
			part.Position = ArenaScale.Out(placeOf())
			part.Parent = folder
			shown += 1
			log:Info("ground mesh part %s shown (size %s)", name, tostring(part.Size))
		end)
	end
	return true, nil
end

-- Columns first..last changed. Those that dropped by at least DigDepth lose their grass; everything within the
-- spill of them moves to fit the new ground. The part made from the mesh shows the change in place.
function GroundMesh.Dig(first: number, last: number)
	if not meshes.Dirt then
		return
	end
	local heights = ArenaContext.baseHeights
	for column = first, last do
		local now = heights[column]
		if (seen[column] or now) - now >= MESH.DigDepth then
			dug[column] = true
		end
		seen[column] = now
	end
	local width = ArenaConfig.ColumnWidth
	local started = os.clock()
	place((first - 1) * width - MESH.Spill - NORMAL_RUN, last * width + MESH.Spill + NORMAL_RUN)
	log:Debug("dig columns %d-%d in %.2f ms", first, last, (os.clock() - started) * 1000)
end

function GroundMesh.Active(): boolean
	return meshes.Dirt ~= nil
end

-- The mesh parts are created asynchronously after Build returns; true once every one is on screen.
function GroundMesh.Drawn(): boolean
	return shown >= #MESH_NAMES
end

function GroundMesh.Reset()
	for _, m in meshes do
		m:Destroy()
	end
	table.clear(meshes)
	shown = 0
	style = nil
	crustMesh = nil
	table.clear(dirtUVs)
	table.clear(built)
	table.clear(xs)
	table.clear(rims)
	table.clear(scallops)
	table.clear(tufts)
	table.clear(dug)
	table.clear(seen)
end

return GroundMesh
