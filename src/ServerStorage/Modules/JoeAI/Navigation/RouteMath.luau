--!strict
--!optimize 2

export type Metrics = {
	routeDistance: number,
	directDistance: number,
	goalError: number,
	initialDirection: Vector3,
	jumpCount: number,
	waypointCount: number,
	detourRatio: number,
}

local EPSILON = 1e-3

local RouteMath = {}

function RouteMath.IsFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

function RouteMath.IsFiniteVector3(value: any): boolean
	if typeof(value) ~= "Vector3" then
		return false
	end

	return RouteMath.IsFiniteNumber(value.X) and RouteMath.IsFiniteNumber(value.Y) and RouteMath.IsFiniteNumber(value.Z)
end

function RouteMath.SafeNumber(value: any, fallback: number, minimum: number, maximum: number): number
	if not RouteMath.IsFiniteNumber(value) then
		local resolved = RouteMath.IsFiniteNumber(fallback) and fallback or minimum
		return math.clamp(resolved, minimum, maximum)
	end

	return math.clamp(value, minimum, maximum)
end

function RouteMath.IsActive(callback: (() -> boolean)?): boolean
	if not callback then
		return true
	end

	local ok, active = pcall(callback)
	return ok and active == true
end

function RouteMath.RootClearance(humanoid: Humanoid, root: BasePart): number
	local clearance = root.Size.Y * 0.5 + humanoid.HipHeight
	local character = root.Parent
	local leg = character and character:FindFirstChild("Left Leg")
	if humanoid.RigType == Enum.HumanoidRigType.R6 and leg and leg:IsA("BasePart") then
		clearance += leg.Size.Y
	end
	return clearance
end

function RouteMath.Horizontal(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

function RouteMath.HorizontalDistance(first: Vector3, second: Vector3): number
	local x = first.X - second.X
	local z = first.Z - second.Z
	return math.sqrt(x * x + z * z)
end

function RouteMath.HorizontalUnit(offset: Vector3): (Vector3?, number)
	local length = math.sqrt(offset.X * offset.X + offset.Z * offset.Z)

	if length <= EPSILON then
		return nil, length
	end

	return Vector3.new(offset.X / length, 0, offset.Z / length), length
end

function RouteMath.Measure(
	waypoints: { PathWaypoint },
	startPosition: Vector3,
	requestedGoal: Vector3,
	resolvedGoal: Vector3
): Metrics
	local routeDistance = 0
	local jumpCount = 0
	local initialDirection = Vector3.zero
	local foundDirection = false
	local previous = startPosition

	for _, waypoint in waypoints do
		local segment = waypoint.Position - previous
		routeDistance += segment.Magnitude

		if not foundDirection then
			local unit = RouteMath.HorizontalUnit(segment)

			if unit then
				initialDirection = unit
				foundDirection = true
			end
		end

		if waypoint.Action == Enum.PathWaypointAction.Jump then
			jumpCount += 1
		end

		previous = waypoint.Position
	end

	local directDistance = (resolvedGoal - startPosition).Magnitude

	return {
		routeDistance = routeDistance,
		directDistance = directDistance,
		goalError = (resolvedGoal - requestedGoal).Magnitude,
		initialDirection = initialDirection,
		jumpCount = jumpCount,
		waypointCount = #waypoints,
		detourRatio = routeDistance / math.max(directDistance, EPSILON),
	}
end

RouteMath.Epsilon = EPSILON

return table.freeze(RouteMath)
