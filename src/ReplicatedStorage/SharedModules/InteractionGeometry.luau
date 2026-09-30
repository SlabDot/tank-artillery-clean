--!strict
--!optimize 2

-- // Roblox Services

local Workspace = game:GetService("Workspace")

-- // Main

local InteractionGeometry = {}

-- // Public Methods

function InteractionGeometry.ReleaseFrame(
	headPosition: Vector3,
	direction: Vector3,
	size: Vector3,
	rotation: CFrame,
	exclude: { Instance }
): CFrame?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = true
	local origin = CFrame.new(headPosition) * rotation
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = exclude
	overlap.RespectCanCollide = true
	overlap.MaxParts = 1
	-- Shapecasts do not detect initial overlap. Reject it before casting so an
	-- object cannot be released on the far side of an adjacent wall.
	if #Workspace:GetPartBoundsInBox(origin, size, overlap) > 0 then
		return nil
	end
	local travel = direction * (size.Magnitude * 0.5 + 2)
	local hit = Workspace:Blockcast(origin, size, travel, params)
	if hit then
		if hit.Distance < 0.75 then
			return nil
		end
		travel = direction * math.max(hit.Distance - 0.15, 0)
	end
	local destination = origin + travel
	if #Workspace:GetPartBoundsInBox(destination, size, overlap) > 0 then
		return nil
	end
	return destination
end

return InteractionGeometry
