--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local RoomGraph = require(ReplicatedStorage.Shared.Config.RoomGraph)

local ROOM_BOUNDS_TAG = "JoeRoom"
local PLAYER_SPAWN_TAG = "JoePlayerSpawn"
local JOE_SPAWN_TAG = "JoeSpawn"
local EXPECTED_PLAYER_SPAWNS = 4

export type Room = {
	id: string,
	floor: string,
	-- One room may be covered by several boxes (an L-shaped hall is two or more parts).
	parts: { BasePart },
}

local HouseService = {}

local log = Log.new("HouseService")
local janitor = Janitor.new()
local rooms: { [string]: Room } = {}
local built = false

-- The builder writes RoomId/Floor on every bounds part; older rooms carry them on the parent Model.
local function roomAttribute(part: BasePart, name: string): string?
	local own = part:GetAttribute(name)
	if type(own) == "string" then
		return own
	end
	local model = part:FindFirstAncestorWhichIsA("Model")
	local inherited = model and model:GetAttribute(name)
	return if type(inherited) == "string" then inherited else nil
end

local function floorFolderOf(part: BasePart): string?
	local roomsFolder = Maps.RoomsFolder()
	if not roomsFolder then
		return nil
	end
	local current: Instance? = part
	while current and current.Parent ~= roomsFolder do
		current = current.Parent
	end
	return if current then current.Name else nil
end

local function collectRooms(): { string }
	local problems: { string } = {}
	table.clear(rooms)

	for _, part in Maps.TaggedParts(ROOM_BOUNDS_TAG) do
		local roomId = roomAttribute(part, "RoomId")
		if not roomId then
			table.insert(problems, `room bounds at {part:GetFullName()} has no RoomId`)
			continue
		end
		local declared = RoomGraph.Rooms[roomId]
		if not declared then
			table.insert(problems, `room '{roomId}' is not declared in RoomGraph`)
			continue
		end

		local floor = roomAttribute(part, "Floor")
		-- A mis-filed room silently breaks Joe's floor transitions, so this is a hard exclusion
		-- rather than an inference from the folder.
		if not floor or floor ~= declared.floor then
			table.insert(problems, `room '{roomId}' says Floor='{floor}' but RoomGraph says '{declared.floor}'`)
			continue
		end
		local folder = floorFolderOf(part)
		if folder and folder ~= floor then
			table.insert(problems, `room '{roomId}' says Floor='{floor}' but sits under '{folder}'`)
			continue
		end

		local room = rooms[roomId]
		if room then
			table.insert(room.parts, part)
		else
			rooms[roomId] = { id = roomId, floor = floor, parts = { part } }
		end
	end

	for id, room in RoomGraph.Rooms do
		if room.indoor and not rooms[id] then
			table.insert(problems, `RoomGraph declares room '{id}' but the house has no bounds tagged for it`)
		end
	end

	return problems
end

local function contains(part: BasePart, position: Vector3): boolean
	local localPos = part.CFrame:PointToObjectSpace(position)
	local half = part.Size / 2
	return math.abs(localPos.X) <= half.X and math.abs(localPos.Y) <= half.Y and math.abs(localPos.Z) <= half.Z
end

local function collectSpawnProblems(): { string }
	local problems: { string } = {}

	local seenIndex: { [number]: boolean } = {}
	local playerSpawns = 0
	for _, part in Maps.TaggedParts(PLAYER_SPAWN_TAG) do
		local index = part:GetAttribute("SpawnIndex")
		if type(index) ~= "number" then
			table.insert(problems, `{part:GetFullName()} is missing required attribute SpawnIndex`)
			continue
		end
		if seenIndex[index] then
			table.insert(problems, `duplicate PlayerSpawn SpawnIndex {index} at {part:GetFullName()}`)
			continue
		end
		seenIndex[index] = true
		playerSpawns += 1
	end
	if playerSpawns ~= EXPECTED_PLAYER_SPAWNS then
		table.insert(
			problems,
			`expected {EXPECTED_PLAYER_SPAWNS} PlayerSpawn parts with SpawnIndex 1-{EXPECTED_PLAYER_SPAWNS}, found {playerSpawns}`
		)
	end

	if #Maps.TaggedParts(JOE_SPAWN_TAG) == 0 then
		table.insert(problems, "no JoeSpawn found; Joe will not spawn")
	end

	return problems
end

function HouseService:GetRoom(roomId: string): Room?
	return rooms[roomId]
end

function HouseService:GetRooms(): { [string]: Room }
	return rooms
end

function HouseService:RoomAt(position: Vector3): string?
	for id, room in rooms do
		for _, part in room.parts do
			if contains(part, position) then
				return id
			end
		end
	end
	return nil
end

function HouseService:IsBuilt(): boolean
	return built
end

-- Player spawn parts ordered by SpawnIndex, so seat n is always the same corner of the yard.
function HouseService:PlayerSpawns(): { BasePart }
	local spawns = Maps.TaggedParts(PLAYER_SPAWN_TAG)
	table.sort(spawns, function(a, b)
		local ai = a:GetAttribute("SpawnIndex")
		local bi = b:GetAttribute("SpawnIndex")
		return (if type(ai) == "number" then ai else math.huge) < (if type(bi) == "number" then bi else math.huge)
	end)
	return spawns
end

-- Highest Priority wins; ties are broken at random so a house with several equal spawns does
-- not start Joe in the same corner every round.
function HouseService:JoeSpawn(): BasePart?
	local best: { BasePart } = {}
	local bestPriority = -math.huge
	for _, part in Maps.TaggedParts(JOE_SPAWN_TAG) do
		local raw = part:GetAttribute("Priority")
		local priority = if type(raw) == "number" then raw else 0
		if priority > bestPriority then
			bestPriority = priority
			best = { part }
		elseif priority == bestPriority then
			table.insert(best, part)
		end
	end
	if #best == 0 then
		return nil
	end
	return best[math.random(#best)]
end

-- Every reason this house cannot host a round. Outside Studio, an empty list is the only thing
-- that lets a round start.
function HouseService:Validate(): { string }
	local problems = Maps.Validate()
	for _, problem in RoomGraph.Validate() do
		table.insert(problems, `RoomGraph: {problem}`)
	end
	for _, problem in collectRooms() do
		table.insert(problems, problem)
	end
	for _, problem in collectSpawnProblems() do
		table.insert(problems, problem)
	end
	return problems
end

function HouseService:Build(): boolean
	self:Teardown()

	local problems = self:Validate()
	for _, problem in problems do
		log:Warn("%s", problem)
	end
	if #problems > 0 then
		-- The authored map does not match WORLD.md yet; Studio still runs the round so everything
		-- else can be playtested, but a live server must never start in a broken house.
		if not RunService:IsStudio() then
			log:Warn("house is not playable; %d problem(s) above", #problems)
			return false
		end
		log:Warn("house has %d problem(s) above; starting anyway because this is Studio", #problems)
	end

	janitor:Add(Maps.MatchProps(), "Destroy")
	built = true

	local roomCount = 0
	for _ in rooms do
		roomCount += 1
	end
	log:Info("house built with %d rooms", roomCount)
	return true
end

function HouseService:Teardown()
	janitor:Cleanup()
	table.clear(rooms)
	built = false
end

function HouseService:Init() end

function HouseService:Start() end

return HouseService
