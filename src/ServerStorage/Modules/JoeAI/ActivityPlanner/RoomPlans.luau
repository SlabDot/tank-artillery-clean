--!strict
--!optimize 2

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Common = require(script.Parent.Common)
local Diagnostics = require(script.Parent.Parent.Diagnostics)
local Types = require(script.Parent.Parent.Types)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local RoomGraph = require(ReplicatedStorage.Shared.Config.RoomGraph)

type ActivityChoice = Types.ActivityChoice
type StrategicIntent = Types.StrategicIntent

type RoomBounds = {
	id: string,
	parts: {BasePart},
	center: Vector3,
}

local ROOM_TAG = "JoeRoom"
local SPOT_NAME = "JoeRoutineSpot"
local OUTDOOR_ROUTES = table.freeze({"HouseRing", "OuterRing"})
local INDOOR_ROUTES = table.freeze({"IndoorGround", "IndoorMiddle", "IndoorTransit"})
-- The ActivitySpot `Activity` value each in-room routine row is performed as.
local ROOM_ACTIVITY: {[string]: string} = table.freeze({
	WalkRoom = "LookAround",
	DwellRoom = "Idle",
	InspectObject = "Inspect",
	Linger = "Idle",
}) :: any
local FALLBACK_ROOM_ACTIVITY = "InspectObject"
local ROOM_ATTEMPTS = 3
local POINT_ATTEMPTS = 8
-- Room bounds are drawn wall to wall; points near the edge put Joe's shoulder in the wall.
local EDGE_MARGIN = 0.8
-- Clear space Joe's rig needs to stand at a point, checked just above the floor.
local STAND_CLEARANCE = Vector3.new(3.5, 5, 3.5)

local getPathResult = Common.GetPathResult

local RoomPlans = {}

local function collectRooms(): {[string]: RoomBounds}
	local rooms: {[string]: RoomBounds} = {}
	for _, instance in CollectionService:GetTagged(ROOM_TAG) do
		if not instance:IsA("BasePart") or not instance:IsDescendantOf(Workspace) then
			continue
		end
		local id = instance:GetAttribute("RoomId")
		local declared = if type(id) == "string" then RoomGraph.Rooms[id] else nil
		if not declared or not declared.indoor then
			continue
		end
		local room = rooms[declared.id]
		if not room then
			room = {id = declared.id, parts = {}, center = Vector3.zero}
			rooms[declared.id] = room
		end
		table.insert(room.parts, instance)
	end
	for _, room in rooms do
		local sum = Vector3.zero
		for _, part in room.parts do
			sum += part.Position
		end
		room.center = sum / #room.parts
	end
	return rooms
end

local function contains(part: BasePart, position: Vector3): boolean
	local localPosition = part.CFrame:PointToObjectSpace(position)
	local half = part.Size * 0.5
	return math.abs(localPosition.X) <= half.X
		and math.abs(localPosition.Y) <= half.Y
		and math.abs(localPosition.Z) <= half.Z
end

local function roomsOf(self: any): {[string]: RoomBounds}
	if not self.rooms then
		self.rooms = collectRooms()
	end
	return self.rooms
end

local function currentRoomId(self: any): string?
	local position = self.rootPart.Position
	for id, room in roomsOf(self) do
		for _, part in room.parts do
			if contains(part, position) then
				return id
			end
		end
	end
	return nil
end

local function rollActivity(self: any): JoeConfig.RoutineActivity
	local rows = JoeConfig.Routine.Activities
	local total = 0
	for _, row in rows do
		total += row.weight
	end
	local roll = self.random:NextNumber() * total
	for _, row in rows do
		roll -= row.weight
		if roll <= 0 then
			return row
		end
	end
	return rows[#rows]
end

local function findRow(id: string): JoeConfig.RoutineActivity?
	for _, row in JoeConfig.Routine.Activities do
		if row.id == id then
			return row
		end
	end
	return nil
end

-- Weighted by the room's authored weight, how recently Joe was there, and how far it is. Every
-- pick lets every other room recover toward full weight, which is what breaks a fixed loop.
local function pickRoom(self: any, exclude: {[string]: boolean}): RoomBounds?
	local rooms = roomsOf(self)
	local here = currentRoomId(self)
	local now = os.clock()
	local falloff = JoeConfig.Routine.RoomDistanceFalloff
	local candidates: {{room: RoomBounds, weight: number}} = {}
	local total = 0
	for id, room in rooms do
		if id == here or exclude[id] or now < (self.roomFailedUntil[id] or 0) then
			continue
		end
		local declared = RoomGraph.Rooms[id]
		local distance = (room.center - self.rootPart.Position).Magnitude
		local weight = declared.baseWeight * (self.roomRecency[id] or 1) / (1 + distance / falloff)
		if weight > 0 then
			total += weight
			table.insert(candidates, {room = room, weight = weight})
		end
	end
	local roll = self.random:NextNumber() * total
	for _, candidate in candidates do
		roll -= candidate.weight
		if roll <= 0 then
			return candidate.room
		end
	end
	return nil
end

local function recordVisit(self: any, roomId: string)
	local routine = JoeConfig.Routine
	for id in roomsOf(self) do
		self.roomRecency[id] = math.min(1, (self.roomRecency[id] or 1) + routine.RecencyRecoveryPerVisit)
	end
	self.roomRecency[roomId] = routine.RecencyPenalty
end

local function pickPoint(self: any, room: RoomBounds): Vector3?
	local rig = self.rootPart.Parent
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = if rig then {rig} else {}
	rayParams.RespectCanCollide = true
	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = if rig then {rig} else {}
	overlapParams.RespectCanCollide = true

	for _ = 1, POINT_ATTEMPTS do
		local part = room.parts[self.random:NextInteger(1, #room.parts)]
		local half = part.Size * 0.5
		local x = self.random:NextNumber(-half.X, half.X) * EDGE_MARGIN
		local z = self.random:NextNumber(-half.Z, half.Z) * EDGE_MARGIN
		local top = part.CFrame:PointToWorldSpace(Vector3.new(x, half.Y - 0.2, z))
		local hit = Workspace:Raycast(top, Vector3.new(0, -part.Size.Y, 0), rayParams)
		if hit and hit.Normal.Y > 0.7 then
			local standBox = CFrame.new(hit.Position + Vector3.new(0, STAND_CLEARANCE.Y * 0.5 + 0.5, 0))
			if #Workspace:GetPartBoundsInBox(standBox, STAND_CLEARANCE, overlapParams) == 0 then
				return hit.Position
			end
		end
	end
	return nil
end

-- One reusable invisible spot: ActivitySpot performs a room visit exactly like a furniture spot,
-- so Joe gets the same look-around, inspect and early-abandon behaviour.
local function routineSpot(self: any): BasePart
	local spot = self.routineSpot
	if spot and spot.Parent then
		return spot
	end
	local created = Instance.new("Part")
	created.Name = SPOT_NAME
	created.Size = Vector3.new(1, 1, 1)
	created.Anchored = true
	created.CanCollide = false
	created.CanQuery = false
	created.CanTouch = false
	created.Transparency = 1
	created.Parent = Workspace
	self.routineSpot = created
	return created
end

-- Seconds until Joe gives up on this activity mid-walk: an exponential draw at the configured
-- per-second chance, so the moment is memoryless and cannot be learned.
local function abandonDeadline(self: any): number
	local rate = JoeConfig.Routine.AbandonChancePerSecond
	return os.clock() + -math.log(1 - self.random:NextNumber()) / rate
end

function RoomPlans.BuildRoomVisit(
	self: any,
	row: JoeConfig.RoutineActivity,
	intent: StrategicIntent?
): ActivityChoice?
	local generation = self.generation
	local tried: {[string]: boolean} = {}
	for _ = 1, ROOM_ATTEMPTS do
		local room = pickRoom(self, tried)
		if not room then
			return nil
		end
		tried[room.id] = true
		local point = pickPoint(self, room)
		if not point then
			continue
		end
		local waypoints, _, result = getPathResult(self, point)
		if result == "cancelled" or self.generation ~= generation then
			return nil
		end
		if not waypoints or not self.strategy:ValidateFixedRoute(point, waypoints) then
			self.roomFailedUntil[room.id] = os.clock() + self.profile.FailedAreaCooldown
			continue
		end

		recordVisit(self, room.id)
		local spot = routineSpot(self)
		local facing = Vector3.new(room.center.X - point.X, 0, room.center.Z - point.Z)
		spot.CFrame = if facing.Magnitude > 0.5
			then CFrame.lookAt(point, point + facing)
			else CFrame.new(point) * CFrame.Angles(0, self.random:NextNumber(0, math.pi * 2), 0)
		spot:SetAttribute("Activity", ROOM_ACTIVITY[row.id] or ROOM_ACTIVITY[FALLBACK_ROOM_ACTIVITY])
		spot:SetAttribute("MinDwellSeconds", row.minSeconds)
		spot:SetAttribute("MaxDwellSeconds", row.maxSeconds)

		Diagnostics.Record("activitySelected", {
			groupId = intent and intent.groupId or 0,
			phase = "ambient",
			position = point,
			destinationSource = "eventPoint",
			state = "activity",
			roomId = room.id,
			routine = row.id,
		})
		return {
			key = "room:" .. room.id,
			state = "activity",
			position = point,
			groupId = intent and intent.groupId or 0,
			duration = 0,
			phase = "ambient",
			deadline = abandonDeadline(self),
			appliesPressure = false,
			cancelOnGroupChange = false,
			destinationSource = "eventPoint",
			preparedWaypoints = waypoints,
			spot = spot,
		}
	end
	return nil
end

-- The calm-state routine: one weighted activity from JoeConfig.Routine each time the last one ends.
function RoomPlans.SelectRoutine(self: any, intent: StrategicIntent?): ActivityChoice?
	local generation = self.generation
	local row = rollActivity(self)

	if row.id == "WalkOutside" or row.id == "PatrolFloor" then
		local plan = self:BuildAmbientPlan(if row.id == "WalkOutside" then OUTDOOR_ROUTES else INDOOR_ROUTES)
		if self.destroyed or self.generation ~= generation then
			return nil
		end
		local choice = plan and self:GetAmbientChoice(plan)
		if choice then
			return choice
		end
		row = findRow("WalkRoom") or row
	elseif row.id == "UseFurniture" then
		local choice = self:SelectSpot(intent, true)
		if self.destroyed or self.generation ~= generation then
			return nil
		end
		if choice then
			choice.deadline = abandonDeadline(self)
			return choice
		end
		row = findRow(FALLBACK_ROOM_ACTIVITY) or row
	end

	return self:BuildRoomVisit(row, intent)
end

function RoomPlans.DestroyRoutine(self: any)
	if self.routineSpot then
		self.routineSpot:Destroy()
		self.routineSpot = nil
	end
end

return RoomPlans
