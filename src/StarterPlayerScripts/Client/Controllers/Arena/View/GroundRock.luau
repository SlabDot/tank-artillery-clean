--!strict
local AssetService = game:GetService("AssetService")

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../Fx/ArenaScale")
local ArenaContext = require("./ArenaContext")
local GroundMesh = require("./GroundMesh")

local ROCK = SceneryConfig.Scenery.Ground.Rock
local BLACK = Color3.new(0, 0, 0)
local FRONT = Vector3.new(0, 0, 1)
local BOUNDS_PAD = 2
local BOUNDS_TOP = ArenaConfig.MaxHeight + 8
local EPSILON = 1e-4
-- Layers share one mesh, so they are stacked a hair apart toward the camera, back to front.
local LAYERS: { { name: string, z: number } } = {
	{ name = "outline", z = 0 },
	{ name = "fill", z = 0.01 },
	{ name = "shade", z = 0.02 },
	{ name = "grass", z = 0.03 },
}
local TOP_LAYER = 0.03
local KINDS = { "Rock", "Cave" }

-- `skyline`: the top of the column, open to the sky, so it carries grass.
type Piece = { lo: number, hi: number, skyline: boolean }
type Palette = { outline: Color3, fill: Color3, shade: Color3, grass: Color3, cave: Color3 }
type Chunk = {
	first: number,
	last: number,
	parts: { [string]: MeshPart },
	meshes: { [string]: EditableMesh },
	generation: number,
	caves: string,
}
type Builder = { mesh: EditableMesh, centre: Vector2, colors: { [string]: number }, normal: number }

local GroundRock = {}

local log = Log.new("GroundRock")
local chunks: { Chunk } = {}
local folder: Folder? = nil
local palette: Palette? = nil
-- Air pockets with no way out to the sky, per column; they get a dark back wall instead of showing the backdrop.
local enclosed: { { Piece } } = {}
-- Chunks are rebuilt one at a time: each growable mesh takes a full share of the client's small editable memory
-- budget until it is frozen, so building them all at once would leave none for the ground.
local queue: { Chunk } = {}
local working = false

local function landColumn(column: number): Terrain.Spans?
	local land = Terrain.LandOf(ArenaContext.heights)
	return land and land[column]
end

-- The rock of a column that is not standing on the floor; the floor-standing ground is GroundView's.
local function piecesOf(column: number): { Piece }
	local spans = landColumn(column)
	local pieces: { Piece } = {}
	if not spans then
		return pieces
	end
	local start = if spans[1] and spans[1] <= ArenaConfig.MinHeight + EPSILON then 3 else 1
	for index = start, #spans, 2 do
		table.insert(pieces, { lo = spans[index], hi = spans[index + 1], skyline = index + 1 == #spans })
	end
	return pieces
end

local function gapsOf(column: number): { Piece }
	local spans = landColumn(column)
	local gaps: { Piece } = {}
	if not spans then
		return gaps
	end
	for index = 2, #spans - 2, 2 do
		table.insert(gaps, { lo = spans[index], hi = spans[index + 1], skyline = false })
	end
	return gaps
end

local function overlaps(a: Piece, b: Piece): boolean
	return a.lo < b.hi and b.lo < a.hi
end

-- Air connected, column to column, to the open sky above the ground is open; every other gap is a closed cave.
local function findEnclosed()
	local columns = #ArenaContext.heights
	local SKY = 1
	local parent: { number } = { SKY }
	local function find(id: number): number
		while parent[id] ~= id do
			parent[id] = parent[parent[id]]
			id = parent[id]
		end
		return id
	end
	local function union(a: number, b: number)
		local rootA, rootB = find(a), find(b)
		if rootA ~= rootB then
			parent[math.max(rootA, rootB)] = math.min(rootA, rootB)
		end
	end
	local gaps: { { Piece } } = table.create(columns)
	local ids: { { number } } = table.create(columns)
	for column = 1, columns do
		gaps[column] = gapsOf(column)
		local row = {}
		for _ in gaps[column] do
			table.insert(parent, #parent + 1)
			table.insert(row, #parent)
		end
		ids[column] = row
	end
	for column = 1, columns do
		local sky: Piece = { lo = ArenaContext.heights[column], hi = math.huge, skyline = false }
		for _, near in { column - 1, column + 1 } do
			if near >= 1 and near <= columns then
				for index, gap in gaps[near] do
					if overlaps(sky, gap) then
						union(SKY, ids[near][index])
					end
				end
			end
		end
		if column < columns then
			for a, gap in gaps[column] do
				for b, other in gaps[column + 1] do
					if overlaps(gap, other) then
						union(ids[column][a], ids[column + 1][b])
					end
				end
			end
		end
	end
	table.clear(enclosed)
	for column = 1, columns do
		local closed: { Piece } = {}
		for index, gap in gaps[column] do
			if find(ids[column][index]) ~= SKY then
				table.insert(closed, gap)
			end
		end
		enclosed[column] = closed
	end
end

local function caveSignature(chunk: Chunk): string
	local parts = {}
	for column = math.max(1, chunk.first - 1), math.min(#enclosed, chunk.last + 1) do
		for _, gap in enclosed[column] do
			table.insert(parts, string.format("%d:%.2f:%.2f", column, gap.lo, gap.hi))
		end
	end
	return table.concat(parts, ",")
end

local function corner(builder: Builder, x: number, y: number, layer: number): number
	return builder.mesh:AddVertex(Vector3.new(x - builder.centre.X, y - builder.centre.Y, layer))
end

-- A quad from the edge (xa, a) to the edge (xb, b), wound counter-clockwise as the camera sees it.
local function quad(builder: Builder, color: string, layer: number, xa: number, a: Piece, xb: number, b: Piece)
	if a.hi - a.lo <= EPSILON and b.hi - b.lo <= EPSILON then
		return
	end
	local m = builder.mesh
	local p1, p2 = corner(builder, xa, a.lo, layer), corner(builder, xb, b.lo, layer)
	local p3, p4 = corner(builder, xb, b.hi, layer), corner(builder, xa, a.hi, layer)
	local id = builder.colors[color]
	for _, triangle in { { p1, p2, p3 }, { p1, p3, p4 } } do
		local face = m:AddTriangle(triangle[1], triangle[2], triangle[3])
		m:SetFaceColors(face, { id, id, id })
		m:SetFaceNormals(face, { builder.normal, builder.normal, builder.normal })
	end
end

local function bands(piece: Piece): { [string]: Piece }
	local outline = ROCK.Outline
	return {
		outline = { lo = piece.lo - outline, hi = piece.hi + outline, skyline = piece.skyline },
		fill = piece,
		shade = { lo = piece.lo, hi = math.min(piece.hi, piece.lo + ROCK.ShadeDepth), skyline = false },
		grass = { lo = math.max(piece.lo, piece.hi - ROCK.GrassDepth), hi = piece.hi, skyline = piece.skyline },
	}
end

-- Joins a piece to one in the next column with sloped quads, so the rock's edges stay smooth between columns. Grass
-- only runs along the skyline; loose rock inside a cave stays bare.
local function bridge(builder: Builder, xa: number, a: Piece, xb: number, b: Piece)
	local from, to = bands(a), bands(b)
	for _, layer in LAYERS do
		local name = layer.name
		if name ~= "grass" or (a.skyline and b.skyline) then
			quad(builder, name, layer.z, xa, from[name], xb, to[name])
		end
	end
end

-- Closes a piece that has no neighbour on one side with a half-column end, its outline wrapping round the end.
local function cap(builder: Builder, x: number, piece: Piece, side: number)
	local reach = ArenaConfig.ColumnWidth / 2
	local pieceBands = bands(piece)
	for _, layer in LAYERS do
		if layer.name ~= "grass" or piece.skyline then
			local band = pieceBands[layer.name]
			local far = x + side * (reach + if layer.name == "outline" then ROCK.Outline else 0)
			quad(builder, layer.name, layer.z, math.min(x, far), band, math.max(x, far), band)
		end
	end
end

-- Draws `source(column)`'s pieces for a chunk, joined to their neighbours: as rock when `solid`, else as cave wall.
-- Returns how many it drew.
local function drawPieces(builder: Builder, chunk: Chunk, source: (number) -> { Piece }, solid: boolean): number
	local columns = #ArenaContext.heights
	local width = ArenaConfig.ColumnWidth
	local count = 0
	local current = source(chunk.first)
	local left: { Piece } = if chunk.first > 1 then source(chunk.first - 1) else {}
	for column = chunk.first, chunk.last do
		local right: { Piece } = if column < columns then source(column + 1) else {}
		local x = Terrain.ColumnCenter(column)
		for _, piece in current do
			local joinedLeft, joinedRight = false, false
			for _, other in left do
				joinedLeft = joinedLeft or overlaps(piece, other)
			end
			for _, other in right do
				if overlaps(piece, other) then
					joinedRight = true
					if solid then
						bridge(builder, x, piece, x + width, other)
					else
						quad(builder, "cave", 0, x, piece, x + width, other)
					end
				end
			end
			for _, side in { -1, 1 } do
				if not (if side < 0 then joinedLeft else joinedRight) then
					if solid then
						cap(builder, x, piece, side)
					else
						local far = x + side * width / 2
						quad(builder, "cave", 0, math.min(x, far), piece, math.max(x, far), piece)
					end
				end
			end
			count += 1
		end
		left, current = current, right
	end
	return count
end

local function newBuilder(chunk: Chunk, m: EditableMesh): Builder
	local colors = palette :: Palette
	local low = Vector2.new((chunk.first - 1) * ArenaConfig.ColumnWidth - BOUNDS_PAD, ArenaConfig.MinHeight - 2)
	local high = Vector2.new(chunk.last * ArenaConfig.ColumnWidth + BOUNDS_PAD, BOUNDS_TOP)
	local builder: Builder = {
		mesh = m,
		centre = (low + high) / 2,
		colors = {
			outline = m:AddColor(colors.outline, 1),
			fill = m:AddColor(colors.fill, 1),
			shade = m:AddColor(colors.shade, 1),
			grass = m:AddColor(colors.grass, 1),
			cave = m:AddColor(colors.cave, 1),
		},
		normal = m:AddNormal(FRONT),
	}
	-- Pins the mesh's bounds, so its part's size and place do not depend on where the rock is.
	local a = corner(builder, low.X, low.Y, 0)
	local b = corner(builder, high.X, high.Y, TOP_LAYER)
	m:AddTriangle(a, b, b)
	return builder
end

local function drop(chunk: Chunk, kind: string)
	local part, mesh = chunk.parts[kind], chunk.meshes[kind]
	if part then
		part:Destroy()
	end
	if mesh then
		mesh:Destroy()
	end
	chunk.parts[kind], chunk.meshes[kind] = nil, nil
end

local function enclosedOf(column: number): { Piece }
	return enclosed[column] or {}
end

-- `kind` "Rock" is the loose rock in front of the playfield; "Cave" the back walls of closed caves, behind the tanks.
local function rebuildKind(chunk: Chunk, kind: string, generation: number)
	local ok, created = pcall(function()
		return AssetService:CreateEditableMesh()
	end)
	if not ok or not created then
		log:WarnOnce("refused", "editable mesh refused: %s", tostring(created))
		return
	end
	local m = created :: EditableMesh
	local builder = newBuilder(chunk, m)
	local solid = kind == "Rock"
	if drawPieces(builder, chunk, if solid then piecesOf else enclosedOf, solid) == 0 then
		m:Destroy()
		drop(chunk, kind)
		return
	end
	local z = if solid then ROCK.Z else ROCK.CaveZ
	local place = ArenaContext.origin + Vector3.new(builder.centre.X, builder.centre.Y, z + TOP_LAYER / 2)
	local frozen = GroundMesh.Freeze(m)
	if frozen then
		m:Destroy()
		m = frozen
	end
	local made, part = pcall(function()
		return AssetService:CreateMeshPartAsync(Content.fromObject(m))
	end)
	if not made or not part or chunk.generation ~= generation or not folder or not folder.Parent then
		if made and part then
			part:Destroy()
		end
		m:Destroy()
		return
	end
	part.Name = `{kind}_{chunk.first}`
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.new(1, 1, 1)
	part.Size = ArenaScale.Vector(part.Size)
	part.Position = ArenaScale.Out(place)
	part.Parent = folder
	drop(chunk, kind)
	chunk.parts[kind], chunk.meshes[kind] = part, m
end

local function work()
	working = true
	while #queue > 0 do
		local chunk = table.remove(queue, 1) :: Chunk
		local generation = chunk.generation
		for _, kind in KINDS do
			if chunk.generation ~= generation or not folder then
				break
			end
			local ok, problem = pcall(function(): string?
				rebuildKind(chunk, kind, generation)
				return nil
			end)
			if not ok then
				log:Error("rebuilding %s rock failed: %s; that chunk may show stale ground", kind, tostring(problem))
			end
		end
	end
	working = false
end

local function rebuild(chunk: Chunk)
	chunk.generation += 1
	chunk.caves = caveSignature(chunk)
	if not table.find(queue, chunk) then
		table.insert(queue, chunk)
	end
	if not working then
		task.spawn(work)
	end
end

local function paletteFor(theme: SceneryConfig.Theme): Palette
	local vector = SceneryConfig.VectorGrounds[theme.vector or ""]
	local fill = if vector then vector.Dirt else theme.soil[1].color
	return {
		outline = if vector then vector.Grass.Rim else fill:Lerp(BLACK, ROCK.OutlineDarken),
		fill = fill,
		shade = if vector and vector.Strata[1] then vector.Strata[1].Color else fill:Lerp(BLACK, ROCK.ShadeDarken),
		grass = if vector then vector.Grass.Body else theme.grass,
		cave = fill:Lerp(BLACK, ROCK.CaveDarken),
	}
end

function GroundRock.Build(container: Instance, theme: SceneryConfig.Theme)
	GroundRock.Reset()
	if not Terrain.LandOf(ArenaContext.heights) then
		return
	end
	palette = paletteFor(theme)
	folder = ArenaContext.MakeFolder("Rock", container)
	findEnclosed()
	local columns = #ArenaContext.heights
	for first = 1, columns, ROCK.ChunkColumns do
		local chunk: Chunk = {
			first = first,
			last = math.min(columns, first + ROCK.ChunkColumns - 1),
			parts = {},
			meshes = {},
			generation = 0,
			caves = "",
		}
		table.insert(chunks, chunk)
		rebuild(chunk)
	end
end

-- Columns first..last changed. Their chunks are rebuilt, and so is any chunk whose closed caves a breach opened.
function GroundRock.Dig(first: number, last: number)
	if not folder then
		return
	end
	findEnclosed()
	for _, chunk in chunks do
		local touched = chunk.last >= first - 1 and chunk.first <= last + 1
		if touched or caveSignature(chunk) ~= chunk.caves then
			rebuild(chunk)
		end
	end
end

function GroundRock.Reset()
	for _, chunk in chunks do
		chunk.generation += 1
		drop(chunk, "Rock")
		drop(chunk, "Cave")
	end
	table.clear(chunks)
	table.clear(enclosed)
	table.clear(queue)
	folder = nil
	palette = nil
end

return GroundRock
