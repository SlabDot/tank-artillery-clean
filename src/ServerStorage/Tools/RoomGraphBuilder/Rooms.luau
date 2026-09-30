--!strict

local CollectionService = game:GetService("CollectionService")

local Contract = require(script.Parent.Contract)

local DEFAULT_SIZE = Vector3.new(24, 14, 24)
local PADDING = Vector3.new(1, 1, 1)
local DEFAULT_NAME = "Room"
local GENERIC_NAMES = { Model = true, Folder = true }
-- A room built from furniture bounds alone is as flat as its tallest prop; this lifts it to a
-- plausible storey so the route nodes and doors in it are still caught.
local APPROXIMATE_MIN_HEIGHT = 18
local VOLUME_COLOR = Color3.fromRGB(80, 170, 255)
local APPROXIMATE_COLOR = Color3.fromRGB(255, 170, 60)

local Rooms = {}

local function commonAncestor(instances: { Instance }): Instance?
	local common: Instance? = instances[1]
	for index = 2, #instances do
		local instance = instances[index]
		while common and instance ~= common and not instance:IsDescendantOf(common) do
			common = common.Parent
		end
	end
	return common
end

-- Furniture is grouped per room as Interior/Rooms/<RoomName>/..., so any selection inside one of
-- those folders names the room after it. A whole Folder or Model selected elsewhere lends its own
-- name; anything else falls back to the default.
local function nameFromSelection(selection: { Instance }): string?
	local sourceName = Contract.RoomSourcePath[#Contract.RoomSourcePath]
	local common = commonAncestor(selection)
	local node = common
	while node and node ~= workspace do
		local parent = node.Parent
		if parent and parent.Name == sourceName then
			return node.Name
		end
		node = parent
	end
	if common and common ~= workspace and (common:IsA("Folder") or common:IsA("Model")) and not GENERIC_NAMES[common.Name] then
		return common.Name
	end
	return nil
end

local function takenIds(): { [string]: boolean }
	local taken: { [string]: boolean } = {}
	for _, room in Contract.Rooms() do
		taken[Contract.RoomIdOf(room)] = true
	end
	return taken
end

function Rooms.UniqueName(base: string): string
	local taken = takenIds()
	if not taken[base] then
		return base
	end
	-- The separator matters: folder names often end in a digit, and "LivingRoom2" + 2 must not
	-- read as a different room called "LivingRoom22".
	local index = 2
	while taken[base .. "_" .. index] do
		index += 1
	end
	return base .. "_" .. index
end

local function centreY(container: Instance): number
	if container:IsA("Model") then
		return (container:GetBoundingBox()).Position.Y
	end
	return (container :: BasePart).Position.Y
end

-- Stamps RoomId/Floor/defaults and files the room (or its multi-part Model) under its floor folder.
function Rooms.Place(room: BasePart)
	local container = Contract.RoomContainer(room)
	local floor = Contract.FloorForY(centreY(container))
	room:SetAttribute("RoomId", Contract.RoomIdOf(room))
	room:SetAttribute("Floor", floor)
	room:SetAttribute("Indoor", floor ~= "outside" and room:GetAttribute("Outdoor") ~= true)
	if room:GetAttribute("BaseWeight") == nil then
		room:SetAttribute("BaseWeight", Contract.RoomDefaults.BaseWeight)
	end
	if room:GetAttribute("Light") == nil then
		room:SetAttribute("Light", Contract.RoomDefaults.Light)
	end
	container.Parent = Contract.FloorFolder(floor)
end

function Rooms.NewVolume(name: string, cframe: CFrame, size: Vector3): BasePart
	local volume = Instance.new("Part")
	volume.Name = name
	volume.Anchored = true
	volume.CanCollide = false
	volume.CanQuery = false
	volume.CanTouch = false
	volume.Transparency = 0.75
	volume.Color = VOLUME_COLOR
	volume.Material = Enum.Material.SmoothPlastic
	volume.TopSurface = Enum.SurfaceType.Smooth
	volume.BottomSurface = Enum.SurfaceType.Smooth
	volume.Size = size
	volume.CFrame = cframe
	CollectionService:AddTag(volume, Contract.RoomTag)
	return volume
end

local function zonesIn(folder: Instance): { BasePart }
	local zones = {}
	for _, descendant in folder:GetDescendants() do
		if descendant:IsA("BasePart") then
			local parent = descendant.Parent
			if Contract.ZoneNames[descendant.Name] or (parent and Contract.ZoneNames[parent.Name]) then
				table.insert(zones, descendant)
			end
		end
	end
	return zones
end

function Rooms.Create(selection: { Instance }, focus: CFrame): (BasePart, string)
	local cframe, size = CFrame.new(focus.Position), DEFAULT_SIZE
	local min, max = Contract.SelectionBounds(selection)
	if min and max then
		local span = max - min
		size = Vector3.new(math.max(span.X, 4), math.max(span.Y, 4), math.max(span.Z, 4)) + PADDING * 2
		cframe = CFrame.new((min + max) * 0.5)
	end

	local room = Rooms.NewVolume(Rooms.UniqueName(nameFromSelection(selection) or DEFAULT_NAME), cframe, size)
	Rooms.Place(room)
	return room, string.format("created %s on %s", room.Name, room:GetAttribute("Floor") :: string)
end

-- One room per folder under Interior/Rooms. Authored Zone/Space parts are copied as the room's
-- volumes (several for an L-shaped room); a folder without any falls back to its furniture bounds
-- and is marked Approximate for a manual fit. Rooms that already exist are left untouched, so this
-- is safe to run again after adding folders.
function Rooms.FromSourceFolders(): string
	local source = Contract.RoomSourceFolder()
	if not source then
		return "no " .. table.concat(Contract.RoomSourcePath, "/") .. " folder in Workspace"
	end

	local taken = takenIds()
	local fromZones, multiPart, approximate, skipped = 0, 0, {}, {}

	for _, folder in source:GetChildren() do
		local roomId = folder.Name
		if taken[roomId] then
			table.insert(skipped, roomId)
			continue
		end

		local volumes = {}
		local zones = zonesIn(folder)
		if #zones > 0 then
			for _, zone in zones do
				table.insert(volumes, Rooms.NewVolume(roomId, zone.CFrame, zone.Size))
			end
			fromZones += 1
		else
			local min, max = Contract.SelectionBounds({ folder })
			if not min or not max then
				table.insert(skipped, roomId .. " (empty)")
				continue
			end
			local height = math.max(max.Y - min.Y + 2, APPROXIMATE_MIN_HEIGHT)
			local size = Vector3.new(max.X - min.X, height, max.Z - min.Z) + PADDING * 2
			local centre = Vector3.new((min.X + max.X) / 2, min.Y - 1 + height / 2, (min.Z + max.Z) / 2)
			local volume = Rooms.NewVolume(roomId, CFrame.new(centre), size)
			volume.Color = APPROXIMATE_COLOR
			volume:SetAttribute("Approximate", true)
			table.insert(volumes, volume)
			table.insert(approximate, roomId)
		end

		if #volumes > 1 then
			local group = Instance.new("Model")
			group.Name = roomId
			for _, volume in volumes do
				volume.Parent = group
			end
			multiPart += 1
		end
		for _, volume in volumes do
			Rooms.Place(volume)
		end
		taken[roomId] = true
	end

	local lines = {
		string.format("created %d rooms from Zone parts (%d of them multi-part), %d approximate from furniture",
			fromZones, multiPart, #approximate),
	}
	if #approximate > 0 then
		table.insert(lines, "approximate (orange) - fit by hand: " .. table.concat(approximate, ", "))
	end
	if #skipped > 0 then
		table.insert(lines, "skipped, already exist: " .. table.concat(skipped, ", "))
	end
	return table.concat(lines, "\n")
end

function Rooms.FitToSelection(room: BasePart, selection: { Instance }): string
	local filtered = {}
	for _, instance in selection do
		if instance ~= room then
			table.insert(filtered, instance)
		end
	end

	local min, max = Contract.SelectionBounds(filtered)
	if not min or not max then
		return "select the geometry to fit around, plus the room"
	end

	local size = max - min
	room.Size = Vector3.new(math.max(size.X, 4), math.max(size.Y, 4), math.max(size.Z, 4)) + PADDING * 2
	room.CFrame = CFrame.new((min + max) * 0.5)
	room:SetAttribute("Approximate", nil)
	room.Color = VOLUME_COLOR
	Rooms.Place(room)
	return string.format("fitted %s to %d instances", Contract.RoomIdOf(room), #filtered)
end

-- Names are the authoring surface: rename the part (or its room Model) in the Explorer, then
-- resync so RoomId, Floor and the folder it lives under all follow.
function Rooms.Resync(): string
	local rooms = Contract.Rooms()
	local moved = 0
	local owner: { [string]: Instance } = {}
	local duplicates: { [string]: boolean } = {}

	for _, room in rooms do
		local previousFloor = room:GetAttribute("Floor")
		Rooms.Place(room)
		if room:GetAttribute("Floor") ~= previousFloor then
			moved += 1
		end
		local roomId = Contract.RoomIdOf(room)
		local container = Contract.RoomContainer(room)
		if owner[roomId] and owner[roomId] ~= container then
			duplicates[roomId] = true
		end
		owner[roomId] = container
	end

	local duplicateCount = 0
	for _ in duplicates do
		duplicateCount += 1
	end
	return string.format("resynced %d room volumes, %d changed floor, %d duplicate room ids", #rooms, moved, duplicateCount)
end

-- Writes the containing RoomId onto every route node, so Strategy and ActivityPlanner can ask
-- which room a node is in without the navigation code learning about rooms.
function Rooms.StampNodes(): string
	local rooms = Contract.Rooms()
	local nodes = Contract.Nodes()
	local stamped, cleared = 0, 0

	for _, node in nodes do
		local room = Contract.RoomAt(node.Position, rooms)
		local roomId = if room
			then Contract.RoomIdOf(room)
			elseif node:GetAttribute("Environment") == "outdoor" then Contract.OutsideId
			else nil
		if roomId then
			if node:GetAttribute("RoomId") ~= roomId then
				stamped += 1
			end
			node:SetAttribute("RoomId", roomId)
		elseif node:GetAttribute("RoomId") ~= nil then
			node:SetAttribute("RoomId", nil)
			cleared += 1
		end
	end

	local unmatched = 0
	for _, node in nodes do
		if node:GetAttribute("RoomId") == nil then
			unmatched += 1
		end
	end

	return string.format("stamped %d nodes, cleared %d, %d of %d still outside every room",
		stamped, cleared, unmatched, #nodes)
end

return Rooms
