--!strict
--!optimize 2

-- // Constants

local GRAVITY = workspace.Gravity
local BASE_MINIMUM_SPEED = 25
local BASE_MAXIMUM_SPEED = 150
local BASE_MAXIMUM_DISTANCE = 65
local FLATNESS_BOOST = 1.35

-- // Main

local ThrowPhysics = {}

-- // Public Methods

function ThrowPhysics.GetMaxDistance(weight: number?): number
	return BASE_MAXIMUM_DISTANCE / math.max(weight or 1, 0.01)
end

function ThrowPhysics.ComputeVelocity(
	aimDirection: Vector3,
	distance: number,
	fallbackHorizontal: Vector3,
	weight: number?
): Vector3
	local safeWeight = math.max(weight or 1, 0.01)
	local minimumSpeed = BASE_MINIMUM_SPEED / safeWeight
	local maximumSpeed = BASE_MAXIMUM_SPEED / safeWeight
	local effectiveDistance = math.max(distance - 2, 0.01)
	local horizontalDirection = Vector3.new(aimDirection.X, 0, aimDirection.Z)
	local horizontalLength = horizontalDirection.Magnitude
	horizontalDirection = if horizontalLength > 0.01 then horizontalDirection.Unit else fallbackHorizontal
	local x = horizontalLength * effectiveDistance
	local y = aimDirection.Y * effectiveDistance
	local radius = math.sqrt(x * x + y * y)
	local requiredSpeed = math.sqrt(GRAVITY * (y + radius))
	local speed = math.clamp(requiredSpeed * FLATNESS_BOOST, minimumSpeed, maximumSpeed)
	if x < 0.01 then
		return Vector3.new(0, speed * (if y >= 0 then 1 else -1), 0)
	end
	local speedSquared = speed * speed
	local discriminant = speedSquared * speedSquared - GRAVITY * (GRAVITY * x * x + 2 * y * speedSquared)
	if discriminant < 0 then
		speed = requiredSpeed
		speedSquared = speed * speed
		discriminant = 0
	end
	local tangent = (speedSquared - math.sqrt(discriminant)) / (GRAVITY * x)
	local angle = math.atan(tangent)
	return horizontalDirection * (speed * math.cos(angle)) + Vector3.new(0, speed * math.sin(angle), 0)
end

return ThrowPhysics