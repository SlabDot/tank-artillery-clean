--!strict
--!optimize 2

-- // Types

export type Segment = {
	CFrame: CFrame,
	Duration: number,
	Pitch: number,
}

-- // Constants

local SPEED = 25
local CURVE_SAMPLES = 12
local ACCELERATION_SEGMENTS = 15
local DECELERATION_SEGMENTS = 15
local MINIMUM_SPEED_FACTOR = 0.5

-- // Local Methods

local function catmullRom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, alpha: number): Vector3
	local exponent = 0.5
	local t0 = 0
	local t1 = t0 + math.max((p1 - p0).Magnitude ^ exponent, 0.001)
	local t2 = t1 + math.max((p2 - p1).Magnitude ^ exponent, 0.001)
	local t3 = t2 + math.max((p3 - p2).Magnitude ^ exponent, 0.001)
	local time = t1 + alpha * (t2 - t1)
	local a1 = p0 * ((t1 - time) / (t1 - t0)) + p1 * ((time - t0) / (t1 - t0))
	local a2 = p1 * ((t2 - time) / (t2 - t1)) + p2 * ((time - t1) / (t2 - t1))
	local a3 = p2 * ((t3 - time) / (t3 - t2)) + p3 * ((time - t2) / (t3 - t2))
	local b1 = a1 * ((t2 - time) / (t2 - t0)) + a2 * ((time - t0) / (t2 - t0))
	local b2 = a2 * ((t3 - time) / (t3 - t1)) + a3 * ((time - t1) / (t3 - t1))
	return b1 * ((t2 - time) / (t2 - t1)) + b2 * ((time - t1) / (t2 - t1))
end

local function buildCurve(points: {Vector3}): {Vector3}
	local curve: {Vector3} = {}
	for index = 2, #points - 2 do
		for sample = 0, CURVE_SAMPLES - 1 do
			table.insert(curve, catmullRom(
				points[index - 1],
				points[index],
				points[index + 1],
				points[index + 2],
				sample / CURVE_SAMPLES
			))
		end
	end
	table.insert(curve, points[#points - 1])
	return curve
end

local function buildSegments(curve: {Vector3}, reverse: boolean, finalCFrame: CFrame?): {Segment}
	local totalSegments = #curve - 1
	local segments: {Segment} = {}
	for index = 1, totalSegments do
		local speedFactor = 1
		if index <= ACCELERATION_SEGMENTS then
			speedFactor = MINIMUM_SPEED_FACTOR
				+ (1 - MINIMUM_SPEED_FACTOR) * (index / ACCELERATION_SEGMENTS)
		end
		local remaining = totalSegments - index + 1
		if remaining <= DECELERATION_SEGMENTS then
			local factor = MINIMUM_SPEED_FACTOR
				+ (1 - MINIMUM_SPEED_FACTOR) * (remaining / DECELERATION_SEGMENTS)
			speedFactor = math.min(speedFactor, factor)
		end
		if curve[index - 1] and curve[index + 2] then
			local incoming = curve[index] - curve[index - 1]
			local outgoing = curve[index + 2] - curve[index + 1]
			if incoming.Magnitude > 0.001 and outgoing.Magnitude > 0.001 then
				speedFactor = math.min(
					speedFactor,
					math.clamp(incoming.Unit:Dot(outgoing.Unit), MINIMUM_SPEED_FACTOR, 1)
				)
			end
		end
		local tangent = curve[index + 1] - curve[index]
		local distance = tangent.Magnitude
		if distance <= 0.001 then
			continue
		end
		local rotation = CFrame.lookAt(Vector3.zero, tangent) * CFrame.Angles(0, math.pi, 0)
		local target = CFrame.new(curve[index + 1]) * rotation
		if reverse and finalCFrame then
			local remainingSegments = totalSegments - index
			if remainingSegments < CURVE_SAMPLES then
				local blend = 1 - remainingSegments / CURVE_SAMPLES
				target = CFrame.new(curve[index + 1]) * rotation:Lerp(finalCFrame.Rotation, blend)
			end
		end
		table.insert(segments, {
			CFrame = target,
			Duration = distance / (SPEED * speedFactor),
			Pitch = 0.5 + (speedFactor - MINIMUM_SPEED_FACTOR) / (1 - MINIMUM_SPEED_FACTOR),
		})
	end
	return segments
end

-- // Main

local JoeCarCurve = {}

-- // Public Methods

function JoeCarCurve.BuildForward(origin: CFrame, waypoints: {BasePart}): {Segment}
	if #waypoints == 0 then
		return {}
	end
	local points = {origin.Position}
	for _, waypoint in waypoints do
		if (waypoint.Position - points[#points]).Magnitude > 0.01 then
			table.insert(points, waypoint.Position)
		end
	end
	if #points < 2 then
		return {}
	end
	local endDirection = points[#points] - points[#points - 1]
	table.insert(points, 1, points[1] + origin.LookVector * 10)
	table.insert(points, points[#points] + (endDirection.Magnitude > 0.01 and endDirection or origin.LookVector * 10))
	return buildSegments(buildCurve(points), false, nil)
end

function JoeCarCurve.BuildReverse(origin: CFrame, waypoints: {BasePart}, finalCFrame: CFrame): {Segment}
	local points = {origin.Position}
	for index = #waypoints - 1, 1, -1 do
		local position = waypoints[index].Position
		if (position - points[#points]).Magnitude > 0.01 then
			table.insert(points, position)
		end
	end
	if (finalCFrame.Position - points[#points]).Magnitude > 0.01 then
		table.insert(points, finalCFrame.Position)
	end
	if #points < 2 then
		return {}
	end
	table.insert(points, 1, points[1] + origin.LookVector * 10)
	table.insert(points, finalCFrame.Position + finalCFrame.LookVector * 10)
	return buildSegments(buildCurve(points), true, finalCFrame)
end

function JoeCarCurve.Evaluate(origin: CFrame, segments: {Segment}, elapsed: number): (CFrame, number, boolean)
	local from = origin
	local remaining = math.max(elapsed, 0)
	for _, segment in segments do
		if remaining <= segment.Duration then
			return from:Lerp(segment.CFrame, math.clamp(remaining / segment.Duration, 0, 1)), segment.Pitch, false
		end
		remaining -= segment.Duration
		from = segment.CFrame
	end
	local pitch = segments[#segments] and segments[#segments].Pitch or 1
	return from, pitch, true
end

return JoeCarCurve
