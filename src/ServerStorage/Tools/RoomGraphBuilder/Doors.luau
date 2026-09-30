--!strict

local CollectionService = game:GetService("CollectionService")

local Contract = require(script.Parent.Contract)

local PROBE_DISTANCES = { 3, 6, 10, 16 }

local Doors = {}

local function sortedDoors(): { Model }
	local doors = Contract.Doors()
	table.sort(doors, function(a, b)
		local pa, pb = a:GetPivot().Position, b:GetPivot().Position
		if pa.Y ~= pb.Y then
			return pa.Y < pb.Y
		end
		if pa.X ~= pb.X then
			return pa.X < pb.X
		end
		return pa.Z < pb.Z
	end)
	return doors
end

local function isInteractive(door: Model): boolean
	return door:FindFirstChild("hitbox") ~= nil
		and door:FindFirstChild("HingeConstraint") ~= nil
		and door:FindFirstChild("Open") ~= nil
end

function Doors.AutoLink(): string
	local rooms = Contract.Rooms()
	if #rooms == 0 then
		return "no rooms yet - draw rooms before linking doors"
	end

	local doors = sortedDoors()
	local linked, halfLinked, unlinked = 0, 0, 0

	for index, door in doors do
		local origin, normal = Contract.DoorPlane(door)

		-- Walks out from the door on one side and returns the first room that is not `exclude`,
		-- so a room volume that reaches through the doorway does not hide the room beyond it. A
		-- side with no room and no roof over it is the outside of the house.
		local function probe(sign: number, exclude: string?): string?
			for _, distance in PROBE_DISTANCES do
				local hit = Contract.RoomAt(origin + normal * (sign * distance), rooms)
				if hit then
					local roomId = Contract.RoomIdOf(hit)
					if roomId ~= exclude then
						return roomId
					end
				end
			end
			if exclude ~= Contract.OutsideId and Contract.IsOutdoors(origin + normal * (sign * PROBE_DISTANCES[2])) then
				return Contract.OutsideId
			end
			return nil
		end

		local roomA = probe(-1, nil)
		local roomB = probe(1, roomA)
		if not roomB then
			local reverseB = probe(1, nil)
			local reverseA = probe(-1, reverseB)
			if reverseA and reverseB then
				roomA, roomB = reverseA, reverseB
			end
		end

		if door:GetAttribute("DoorId") == nil then
			door:SetAttribute("DoorId", string.format("Door%02d", index))
		end
		door:SetAttribute("RoomA", roomA or "")
		door:SetAttribute("RoomB", roomB or "")
		door:SetAttribute("Interactive", isInteractive(door))
		if door:GetAttribute("JoeCanUse") == nil then
			door:SetAttribute("JoeCanUse", Contract.DoorDefaults.JoeCanUse)
		end
		if door:GetAttribute("Locked") == nil then
			door:SetAttribute("Locked", Contract.DoorDefaults.Locked)
		end
		if door:GetAttribute("KeyItem") == nil then
			door:SetAttribute("KeyItem", Contract.DoorDefaults.KeyItem)
		end
		if door:GetAttribute("NoiseLoudness") == nil then
			door:SetAttribute("NoiseLoudness", Contract.DoorDefaults.NoiseLoudness)
		end
		CollectionService:AddTag(door, Contract.DoorTag)

		if roomA and roomB then
			linked += 1
		elseif roomA or roomB then
			halfLinked += 1
		else
			unlinked += 1
		end
	end

	return string.format("%d doors: %d linked both sides, %d one side, %d neither",
		#doors, linked, halfLinked, unlinked)
end

-- Selected door gets its two rooms from the two selected rooms, for the cases the probe
-- cannot resolve (a door opening into a stairwell, a door flush with a wall).
-- Any piece of a doorway (its Leaf, its Frame, a rig part) resolves to the doorway model itself.
local function doorOf(instance: Instance): Model?
	local folder = Contract.DoorsFolder()
	if not folder then
		return nil
	end
	local node: Instance? = instance
	while node and node.Parent ~= folder do
		node = node.Parent
	end
	return if node and node:IsA("Model") then node else nil
end

local function selectedRoomId(instance: Instance): string?
	if instance:IsA("BasePart") and CollectionService:HasTag(instance, Contract.RoomTag) then
		return Contract.RoomIdOf(instance)
	end
	if instance:IsA("Model") then
		for _, child in instance:GetChildren() do
			if child:IsA("BasePart") and CollectionService:HasTag(child, Contract.RoomTag) then
				return instance.Name
			end
		end
	end
	return nil
end

function Doors.LinkSelection(selection: { Instance }): string
	local door: Model? = nil
	local picked: { string } = {}
	local seen: { [string]: boolean } = {}

	for _, instance in selection do
		local roomId = selectedRoomId(instance)
		if roomId then
			if not seen[roomId] then
				seen[roomId] = true
				table.insert(picked, roomId)
			end
		elseif not door then
			door = doorOf(instance)
		end
	end

	if not door then
		return "select one door (any part of it) plus two rooms"
	end
	if #picked ~= 2 then
		return string.format("select exactly two different rooms (got %d)", #picked)
	end

	door:SetAttribute("RoomA", picked[1])
	door:SetAttribute("RoomB", picked[2])
	door:SetAttribute("Interactive", isInteractive(door))
	CollectionService:AddTag(door, Contract.DoorTag)

	return string.format("%s joins %s and %s", tostring(door:GetAttribute("DoorId")), picked[1], picked[2])
end

-- Names each linked door after the two rooms it joins ("Bathroom 2 - LaundryRooms"), with Outside
-- always second. DoorId follows the name, and FrameId references to a renamed door (the halves of
-- a double door share one frame) are rewritten so they keep pointing at the right model.
function Doors.RenameByRooms(): string
	local doors = sortedDoors()
	local newNames: { [Model]: string } = {}
	local byOldName: { [string]: string } = {}
	local counts: { [string]: number } = {}
	local unlinked = {}

	for _, door in doors do
		local a, b = door:GetAttribute("RoomA"), door:GetAttribute("RoomB")
		if type(a) ~= "string" or type(b) ~= "string" or a == "" or b == "" then
			table.insert(unlinked, door.Name)
			continue
		end
		local first, second = a, b
		if second < first then
			first, second = second, first
		end
		if first == Contract.OutsideId then
			first, second = second, first
		end
		local base = first .. " - " .. second
		counts[base] = (counts[base] or 0) + 1
		local name = if counts[base] == 1 then base else base .. " #" .. counts[base]
		newNames[door] = name
		byOldName[door.Name] = name
	end

	local renamed = 0
	for door, name in newNames do
		if door.Name ~= name then
			renamed += 1
		end
		door.Name = name
		door:SetAttribute("DoorId", name)
	end
	for _, door in doors do
		local frameId = door:GetAttribute("FrameId")
		if type(frameId) == "string" and byOldName[frameId] then
			door:SetAttribute("FrameId", byOldName[frameId])
		end
	end

	local summary = string.format("renamed %d doors after the rooms they join", renamed)
	if #unlinked > 0 then
		summary ..= "\nkept, not linked on both sides: " .. table.concat(unlinked, ", ")
	end
	return summary
end

function Doors.Report(): string
	local doors = Contract.Doors()
	local interactive, dead = 0, 0
	local perFloor: { [string]: number } = {}

	for _, door in doors do
		if isInteractive(door) then
			interactive += 1
		else
			dead += 1
			local floor = Contract.FloorForY(door:GetPivot().Position.Y)
			perFloor[floor] = (perFloor[floor] or 0) + 1
		end
	end

	local parts = {}
	for floor, count in perFloor do
		table.insert(parts, string.format("%s=%d", floor, count))
	end
	table.sort(parts)

	return string.format("%d doors: %d interactive, %d inert [%s]",
		#doors, interactive, dead, table.concat(parts, " "))
end

return Doors
