--!strict

local CollectionService = game:GetService("CollectionService")

local Contract = require(script.Parent.Contract)

local Validate = {}

local function reachable(startId: string): { [string]: boolean }
	local neighbours: { [string]: { string } } = {}

	local function join(a: string, b: string)
		local list = neighbours[a]
		if not list then
			list = {}
			neighbours[a] = list
		end
		table.insert(list, b)
	end

	for _, door in Contract.Doors() do
		local a = door:GetAttribute("RoomA")
		local b = door:GetAttribute("RoomB")
		if type(a) == "string" and type(b) == "string" and a ~= "" and b ~= "" then
			join(a, b)
			join(b, a)
		end
	end

	local reached: { [string]: boolean } = { [startId] = true }
	local queue = { startId }
	local head = 1
	while head <= #queue do
		local current = queue[head]
		head += 1
		for _, neighbour in neighbours[current] or {} do
			if not reached[neighbour] then
				reached[neighbour] = true
				table.insert(queue, neighbour)
			end
		end
	end

	return reached
end

function Validate.Run(): { string }
	local problems = {}
	local rooms = Contract.Rooms()

	if #rooms == 0 then
		table.insert(problems, "no rooms tagged " .. Contract.RoomTag)
		return problems
	end

	local roomIds: { string } = {}
	local owner: { [string]: Instance } = {}
	local duplicated: { [string]: boolean } = {}
	local approximate: { [string]: boolean } = {}

	for _, room in rooms do
		local roomId = Contract.RoomIdOf(room)
		local container = Contract.RoomContainer(room)
		if not owner[roomId] then
			owner[roomId] = container
			table.insert(roomIds, roomId)
		elseif owner[roomId] ~= container and not duplicated[roomId] then
			duplicated[roomId] = true
			table.insert(problems, string.format("room id '%s' is used by two separate rooms", roomId))
		end
		if room:GetAttribute("RoomId") ~= roomId then
			table.insert(problems, string.format("room '%s' RoomId is stale - run Resync", roomId))
		end
		if room.CanCollide then
			table.insert(problems, string.format("room '%s' has a collidable volume that will block pathfinding", roomId))
		end
		if room:GetAttribute("Approximate") == true and not approximate[roomId] then
			approximate[roomId] = true
			table.insert(problems, string.format("room '%s' is approximate (built from furniture) - fit it to the walls", roomId))
		end
	end

	local roomsWithNodes: { [string]: boolean } = {}
	local unmatchedNodes = 0
	for _, node in Contract.Nodes() do
		local roomId = node:GetAttribute("RoomId")
		if type(roomId) == "string" then
			roomsWithNodes[roomId] = true
		elseif node:GetAttribute("Environment") == "indoor" then
			unmatchedNodes += 1
		end
	end

	if unmatchedNodes > 0 then
		table.insert(problems, string.format("%d indoor route nodes sit outside every room", unmatchedNodes))
	end

	for _, roomId in roomIds do
		if not roomsWithNodes[roomId] then
			table.insert(problems, string.format("room '%s' contains no route node - Joe can never go there", roomId))
		end
	end

	local taggedDoors = 0
	for _, door in Contract.Doors() do
		if CollectionService:HasTag(door, Contract.DoorTag) then
			taggedDoors += 1
			local doorId = tostring(door:GetAttribute("DoorId"))
			local a = door:GetAttribute("RoomA")
			local b = door:GetAttribute("RoomB")
			if a == "" or b == "" or a == nil or b == nil then
				table.insert(problems, string.format("door '%s' is not linked to two rooms", doorId))
			else
				for _, side in { a, b } do
					if not owner[side :: string] and side ~= Contract.OutsideId then
						table.insert(problems, string.format("door '%s' names unknown room '%s'", doorId, tostring(side)))
					end
				end
			end
			if door:GetAttribute("Interactive") == false then
				table.insert(problems, string.format("door '%s' has no hinge - Joe cannot open it", doorId))
			end
		end
	end

	if taggedDoors == 0 then
		table.insert(problems, "no doors tagged - run Auto-link doors")
	end

	local reached = reachable(roomIds[1])
	for _, roomId in roomIds do
		if not reached[roomId] then
			table.insert(problems, string.format("room '%s' is not reachable through any door link", roomId))
		end
	end

	return problems
end

return Validate
