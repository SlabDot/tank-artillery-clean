--!strict

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Contract = require(script.Parent.Contract)
local Rooms = require(script.Parent.Rooms)

local CELL = 2
local SCAN_STEP = 4
local SCAN_MARGIN = 30
local SCAN_MAX_LAYERS = 10
local STANDING_HEADROOM = 7
-- A fill that reaches this many cells has escaped the building; it is dropped, not turned into a room.
local MAX_CELLS = 6000
-- A region reached from a route node, a door or a rough room is real even when small; one found
-- only by the floor scan must beat a bed or table top, which also read as standable surfaces.
local MIN_CELLS = 8
local MIN_SCAN_CELLS = 30
local SEED_FLOOR_REACH = 14
local STEP_FLOOR_REACH = 5
local FLOOR_TOLERANCE = 1.5
-- Walls and closed door leaves reach through this band above the floor; tables, chairs and beds
-- stay below it, so furniture does not punch holes in a room.
local BLOCKER_BAND_CENTRE = 8
local BLOCKER_BAND_HEIGHT = 3
local CEILING_MIN = 8
local CEILING_MAX = 22
local CEILING_DEFAULT = 16
local DOOR_PROBE_DISTANCE = 6
-- An approximate room claims a region when enough of its furniture stands inside it.
local MATCH_MIN_PARTS = 3
local MATCH_MIN_SHARE = 0.4
local NODE_HEIGHT_TOLERANCE = 4
local GENERATED = "Space"
local GENERATED_VALUES = { Corridor = true, Space = true }
local SPACE_COLOR = Color3.fromRGB(110, 220, 130)
local OUTDOOR_COLOR = Color3.fromRGB(240, 220, 90)
local NEIGHBOURS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local Corridors = {}

type Cell = { x: number, z: number }
type Rect = { x0: number, z0: number, x1: number, z1: number }
type Seed = { position: Vector3, minCells: number }

local function cellKey(x: number, z: number): string
	return x .. "," .. z
end

local function cellOf(position: Vector3): (number, number)
	return math.floor(position.X / CELL + 0.5), math.floor(position.Z / CELL + 0.5)
end

local function capitalise(text: string): string
	return string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)
end

local function ignoredForGeometry(): { Instance }
	local ignored = {}
	for _, name in { "JoeNPC", Contract.RoomsFolderName, "PlayerSpawns", "PathfindingPoints", "Lobby" } do
		local instance = Workspace:FindFirstChild(name)
		if instance then
			table.insert(ignored, instance)
		end
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignored, player.Character)
		end
	end
	return ignored
end

-- Greedy merge of grid cells into as few boxes as possible, row-major, so a room becomes a
-- handful of volumes rather than one per cell.
local function toRects(cells: { Cell }): { Rect }
	local present: { [string]: boolean } = {}
	for _, cell in cells do
		present[cellKey(cell.x, cell.z)] = true
	end
	table.sort(cells, function(a, b)
		if a.z ~= b.z then
			return a.z < b.z
		end
		return a.x < b.x
	end)

	local used: { [string]: boolean } = {}
	local rects: { Rect } = {}
	local function free(x: number, z: number): boolean
		local key = cellKey(x, z)
		return present[key] == true and not used[key]
	end

	for _, cell in cells do
		if free(cell.x, cell.z) then
			local x1 = cell.x
			while free(x1 + 1, cell.z) do
				x1 += 1
			end
			local z1 = cell.z
			while true do
				local fullRow = true
				for x = cell.x, x1 do
					if not free(x, z1 + 1) then
						fullRow = false
						break
					end
				end
				if not fullRow then
					break
				end
				z1 += 1
			end
			for x = cell.x, x1 do
				for z = cell.z, z1 do
					used[cellKey(x, z)] = true
				end
			end
			table.insert(rects, { x0 = cell.x, z0 = cell.z, x1 = x1, z1 = z1 })
		end
	end
	return rects
end

function Corridors.Clear(): string
	local removed = 0
	for _, room in Contract.Rooms() do
		if GENERATED_VALUES[room:GetAttribute("Generated")] then
			local container = Contract.RoomContainer(room)
			room:Destroy()
			removed += 1
			if container ~= room and #container:GetChildren() == 0 then
				container:Destroy()
			end
		end
	end
	return string.format("removed %d generated room volumes", removed)
end

-- Rebuilds every generated room from scratch: clears the previous run, then flood-fills all
-- walkable indoor floor that no authored room covers. Approximate rooms are ignored while filling
-- and replaced by the region holding most of their furniture, which gives them their real shape.
function Corridors.Generate(): string
	Corridors.Clear()

	local fixedRooms: { BasePart } = {}
	local approximate: { [string]: { BasePart } } = {}
	for _, room in Contract.Rooms() do
		if room:GetAttribute("Approximate") == true then
			local roomId = Contract.RoomIdOf(room)
			local list = approximate[roomId]
			if not list then
				list = {}
				approximate[roomId] = list
			end
			table.insert(list, room)
		else
			table.insert(fixedRooms, room)
		end
	end

	local ignored = ignoredForGeometry()
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Exclude
	rays.FilterDescendantsInstances = ignored
	rays.RespectCanCollide = true
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = ignored
	overlap.RespectCanCollide = true
	local isOutdoors = Contract.OutdoorTest()

	local function floorBelow(x: number, y: number, z: number, reach: number): number?
		local hit = Workspace:Raycast(Vector3.new(x, y, z), Vector3.new(0, -reach, 0), rays)
		return if hit then hit.Position.Y else nil
	end

	local function ceilingHeight(x: number, floorY: number, z: number): number
		local hit = Workspace:Raycast(Vector3.new(x, floorY + 2, z), Vector3.new(0, CEILING_MAX, 0), rays)
		if not hit then
			return CEILING_DEFAULT
		end
		return math.clamp(hit.Position.Y - floorY, CEILING_MIN, CEILING_MAX)
	end

	-- An indoor fill stays under the roof and an outdoor one stays out from under it, so a
	-- balcony never bleeds into the bedroom behind its door, or the other way round.
	local function walkable(ix: number, iz: number, floorY: number, outdoor: boolean): boolean
		local x, z = ix * CELL, iz * CELL
		local floorHere = floorBelow(x, floorY + 2, z, STEP_FLOOR_REACH)
		if not floorHere or math.abs(floorHere - floorY) > FLOOR_TOLERANCE then
			return false
		end
		if isOutdoors(Vector3.new(x, floorY + 2, z)) ~= outdoor then
			return false
		end
		local band = Vector3.new(x, floorY + BLOCKER_BAND_CENTRE, z)
		if Contract.RoomAt(band, fixedRooms) then
			return false
		end
		local size = Vector3.new(CELL * 0.9, BLOCKER_BAND_HEIGHT, CELL * 0.9)
		return #Workspace:GetPartBoundsInBox(CFrame.new(band), size, overlap) == 0
	end

	local seeds: { Seed } = {}
	local indoorNodes: { BasePart } = {}
	for _, node in Contract.Nodes() do
		if node:GetAttribute("Environment") == "indoor" then
			table.insert(indoorNodes, node)
			if not Contract.RoomAt(node.Position, fixedRooms) then
				table.insert(seeds, { position = node.Position, minCells = MIN_CELLS })
			end
		end
	end
	for _, door in Contract.Doors() do
		local origin, normal = Contract.DoorPlane(door)
		for _, sign in { -1, 1 } do
			local point = origin + normal * (sign * DOOR_PROBE_DISTANCE)
			if not Contract.RoomAt(point, fixedRooms) then
				table.insert(seeds, { position = point, minCells = MIN_CELLS })
			end
		end
	end
	for _, volumes in approximate do
		for _, volume in volumes do
			table.insert(seeds, { position = volume.Position, minCells = MIN_CELLS })
		end
	end
	local footprintMin, footprintMax = Contract.Footprint()
	if footprintMin and footprintMax then
		local top = footprintMax.Y + SCAN_MARGIN
		local depth = top - (footprintMin.Y - SCAN_MARGIN)
		for x = footprintMin.X, footprintMax.X, SCAN_STEP do
			for z = footprintMin.Z, footprintMax.Z, SCAN_STEP do
				local y = top
				for _ = 1, SCAN_MAX_LAYERS do
					local hit = Workspace:Raycast(Vector3.new(x, y, z), Vector3.new(0, -depth, 0), rays)
					if not hit then
						break
					end
					local floorY = hit.Position.Y
					local blocked = Workspace:Raycast(Vector3.new(x, floorY + 0.5, z), Vector3.new(0, STANDING_HEADROOM, 0), rays)
					if hit.Normal.Y > 0.7 and not blocked then
						table.insert(seeds, { position = Vector3.new(x, floorY + 1, z), minCells = MIN_SCAN_CELLS })
					end
					y = floorY - 0.6
				end
			end
		end
	end

	local sourceFolder = Contract.RoomSourceFolder()
	local claimed: { [string]: boolean } = {}
	local created: { string } = {}
	local fitted: { string } = {}
	local outdoorSeeds, tooSmall, escaped, openOutside = 0, 0, 0, 0

	local function matchApproximate(region: { [string]: boolean }, floorY: number): string?
		if not sourceFolder then
			return nil
		end
		local bestId, bestCount = nil, 0
		for roomId in approximate do
			local folder = sourceFolder:FindFirstChild(roomId)
			if folder then
				local inside, considered = 0, 0
				for _, part in folder:GetDescendants() do
					if part:IsA("BasePart") and part.Position.Y >= floorY - 1 and part.Position.Y <= floorY + CEILING_MAX then
						considered += 1
						local cx, cz = cellOf(part.Position)
						local hit = region[cellKey(cx, cz)]
						for _, step in NEIGHBOURS do
							hit = hit or region[cellKey(cx + step[1], cz + step[2])]
						end
						if hit then
							inside += 1
						end
					end
				end
				if inside >= MATCH_MIN_PARTS and considered > 0 and inside / considered >= MATCH_MIN_SHARE and inside > bestCount then
					bestId, bestCount = roomId, inside
				end
			end
		end
		return bestId
	end

	local function containsRouteNode(region: { [string]: boolean }, floorY: number): boolean
		for _, node in indoorNodes do
			local cx, cz = cellOf(node.Position)
			if region[cellKey(cx, cz)] and math.abs(node.Position.Y - floorY) <= NODE_HEIGHT_TOLERANCE then
				return true
			end
		end
		return false
	end

	for _, seed in seeds do
		local position = seed.position
		local floorY = floorBelow(position.X, position.Y + 2, position.Z, SEED_FLOOR_REACH)
		if not floorY then
			continue
		end
		local level = math.floor(floorY + 0.5)
		local sx, sz = cellOf(position)
		if claimed[cellKey(sx, sz) .. "@" .. level] then
			continue
		end
		local outdoor = isOutdoors(Vector3.new(position.X, floorY + 2, position.Z))
		if outdoor then
			outdoorSeeds += 1
		end
		if not walkable(sx, sz, floorY, outdoor) then
			continue
		end

		local cells: { Cell } = {}
		local seen: { [string]: boolean } = { [cellKey(sx, sz)] = true }
		local queue: { Cell } = { { x = sx, z = sz } }
		local head = 1
		local overflowed = false
		while head <= #queue do
			local cell = queue[head]
			head += 1
			if walkable(cell.x, cell.z, floorY, outdoor) then
				table.insert(cells, cell)
				if #cells >= MAX_CELLS then
					overflowed = true
					break
				end
				for _, step in NEIGHBOURS do
					local nx, nz = cell.x + step[1], cell.z + step[2]
					local key = cellKey(nx, nz)
					if not seen[key] then
						seen[key] = true
						table.insert(queue, { x = nx, z = nz })
					end
				end
			end
		end

		local region: { [string]: boolean } = {}
		for _, cell in cells do
			region[cellKey(cell.x, cell.z)] = true
			claimed[cellKey(cell.x, cell.z) .. "@" .. level] = true
		end
		if overflowed then
			-- Outdoors this is the open yard, which doors already link to as Outside; indoors it
			-- means a fill escaped through a gap and must not become a room.
			if outdoor then
				openOutside += 1
			else
				escaped += 1
			end
			continue
		end
		if #cells < seed.minCells then
			tooSmall += 1
			continue
		end

		local name: string
		local isFitted = false
		local matchedId = if outdoor then nil else matchApproximate(region, floorY)
		if matchedId then
			for _, volume in approximate[matchedId] do
				local container = Contract.RoomContainer(volume)
				volume:Destroy()
				if container ~= volume and #container:GetChildren() == 0 then
					container:Destroy()
				end
			end
			approximate[matchedId] = nil
			name = matchedId
			isFitted = true
		else
			local floor = Contract.FloorForY(floorY + 4)
			local base = if outdoor
				then capitalise(floor) .. " Outdoor"
				elseif floor == "basement" then "Basement Room"
				elseif containsRouteNode(region, floorY) then capitalise(floor) .. " Hall"
				else capitalise(floor) .. " Room"
			name = Rooms.UniqueName(base)
		end

		local height = ceilingHeight(sx * CELL, floorY, sz * CELL) + 1
		local volumes: { BasePart } = {}
		for _, rect in toRects(cells) do
			local width = (rect.x1 - rect.x0 + 1) * CELL
			local depth = (rect.z1 - rect.z0 + 1) * CELL
			local centre = Vector3.new(
				(rect.x0 + rect.x1) / 2 * CELL,
				floorY - 1 + height / 2,
				(rect.z0 + rect.z1) / 2 * CELL
			)
			local volume = Rooms.NewVolume(name, CFrame.new(centre), Vector3.new(width, height, depth))
			if isFitted then
				volume:SetAttribute("Fitted", true)
			else
				volume.Color = if outdoor then OUTDOOR_COLOR else SPACE_COLOR
				volume:SetAttribute("Generated", GENERATED)
			end
			if outdoor then
				volume:SetAttribute("Outdoor", true)
			end
			table.insert(volumes, volume)
		end
		if #volumes > 1 then
			local group = Instance.new("Model")
			group.Name = name
			for _, volume in volumes do
				volume.Parent = group
			end
		end
		for _, volume in volumes do
			Rooms.Place(volume)
		end

		local entry = string.format("%s (%d sq studs, %d volumes%s)", name, #cells * CELL * CELL, #volumes,
			if outdoor then ", OUTDOOR" else "")
		table.insert(if isFitted then fitted else created, entry)
	end

	local stillApproximate = {}
	for roomId in approximate do
		table.insert(stillApproximate, roomId)
	end
	table.sort(stillApproximate)

	local lines = { string.format("generated %d rooms for uncovered space, fitted %d approximate rooms to their real shape",
		#created, #fitted) }
	for _, entry in fitted do
		table.insert(lines, "  fitted " .. entry)
	end
	for _, entry in created do
		table.insert(lines, "  new    " .. entry)
	end
	if #stillApproximate > 0 then
		table.insert(lines, "still approximate: " .. table.concat(stillApproximate, ", "))
	end
	table.insert(lines, string.format(
		"seeds: %d total, %d outdoors; regions: %d too small (furniture tops, stair treads), %d open yard (left as Outside), %d escaped",
		#seeds, outdoorSeeds, tooSmall, openOutside, escaped))
	return table.concat(lines, "\n")
end

return Corridors
