--!strict
--!optimize 2

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type TargetSnapshot = Types.TargetSnapshot

local RouteSafety = {}

local function getSegmentDistance(point: Vector3, startPosition: Vector3, endPosition: Vector3): number
	local segment = endPosition - startPosition
	local lengthSquared = segment:Dot(segment)
	if lengthSquared <= 0.01 then
		return (point - startPosition).Magnitude
	end
	local alpha = math.clamp((point - startPosition):Dot(segment) / lengthSquared, 0, 1)
	return (point - (startPosition + segment * alpha)).Magnitude
end

function RouteSafety.ValidateFixedRoute(self: any, destination: Vector3, waypoints: {any}?): boolean
	for _, snapshot in self.registry:GetSnapshots() do
		if (snapshot.position - destination).Magnitude < Config.StrategicDestinationClearance then
			return false
		end
		if waypoints then
			for _, waypoint in waypoints do
				local position = waypoint.Position or waypoint.position
				if typeof(position) == "Vector3"
					and (snapshot.position - position).Magnitude < Config.StrategicPathClearance
				then
					return false
				end
			end
		end
	end
	return true
end

function RouteSafety.ValidateStrategicProgress(
	self: any,
	origin: Vector3,
	destination: Vector3,
	finalDestination: Vector3?
): boolean
	local fixedDestination = finalDestination or destination
	for _, snapshot in self.registry:GetSnapshots() do
		if (snapshot.position - fixedDestination).Magnitude < Config.StrategicDestinationClearance
			or (snapshot.position - origin).Magnitude < Config.StrategicPathClearance
			or getSegmentDistance(snapshot.position, origin, destination) < Config.StrategicPathClearance
		then
			return false
		end
	end
	return true
end

function RouteSafety.ValidateRetreat(
	self: any,
	groupId: number,
	destination: Vector3,
	waypoints: {any}?,
	origin: Vector3?,
	progressDestination: Vector3?
): boolean
	local group = self:GetGroup(groupId)
	local snapshots: {TargetSnapshot} = self.registry:GetSnapshots()
	for _, snapshot in snapshots do
		local destinationDistance = (snapshot.position - destination).Magnitude
		local requiredDistance = group and table.find(group.players, snapshot.player)
			and Config.StrategicRetreatDistance
			or Config.StrategicDestinationClearance
		if destinationDistance < requiredDistance then
			return false
		end

		if origin then
			local segmentDestination = progressDestination or destination
			local originDistance = (snapshot.position - origin).Magnitude
			local progressDistance = (snapshot.position - segmentDestination).Magnitude
			if originDistance >= Config.StrategicPathClearance then
				if getSegmentDistance(snapshot.position, origin, segmentDestination)
					< Config.StrategicPathClearance
				then
					return false
				end
			elseif progressDistance + 1 < originDistance
				or (segmentDestination - origin):Dot(origin - snapshot.position) < 0
			then
				return false
			end
		end

		if waypoints then
			local previousDistance: number? = nil
			for _, waypoint in waypoints do
				local position = waypoint.Position or waypoint.position
				if typeof(position) ~= "Vector3" then
					continue
				end
				local distance = (snapshot.position - position).Magnitude
				if previousDistance
					and previousDistance < Config.StrategicPathClearance
					and distance + 1 < previousDistance
				then
					return false
				end
				if previousDistance
					and previousDistance >= Config.StrategicPathClearance
					and distance < Config.StrategicPathClearance
				then
					return false
				end
				previousDistance = distance
			end
		end
	end
	return true
end

return RouteSafety
