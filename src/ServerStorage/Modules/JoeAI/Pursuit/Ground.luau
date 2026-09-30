--!strict
--!optimize 2

-- // Roblox Services

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

-- // Imports

local Config = require(script.Parent.Parent.Config)

-- // Types

type RaycastCacheEntry = {
	params: RaycastParams,
	expiresAt: number,
}

-- // Constants

local RAYCAST_CACHE_LIFETIME = 0.5

-- // Main

local Ground = {}

local raycastParamsCache: {[Instance]: RaycastCacheEntry} = setmetatable({}, {
	__mode = "k",
}) :: any

-- // Public Methods

function Ground.FiniteNonNegative(value: any, fallback: number): number
	if typeof(value) ~= "number"
		or value ~= value
		or value == math.huge
		or value == -math.huge
		or value < 0
	then
		return fallback
	end
	return value
end

function Ground.IsFiniteVector3(value: Vector3): boolean
	return value.X == value.X
		and value.Y == value.Y
		and value.Z == value.Z
		and math.abs(value.X) < math.huge
		and math.abs(value.Y) < math.huge
		and math.abs(value.Z) < math.huge
end

function Ground.Horizontal(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

function Ground.GetWorldRaycastParams(context: any): RaycastParams
	local rig: Instance = context.rig
	local cached = raycastParamsCache[rig]
	local now = os.clock()
	if cached and now < cached.expiresAt then
		return cached.params
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	params.CollisionGroup = context.rootPart.CollisionGroup

	local exclusions: {Instance} = {context.rig}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(exclusions, player.Character)
		end
	end
	params.FilterDescendantsInstances = exclusions
	raycastParamsCache[rig] = {
		params = params,
		expiresAt = now + RAYCAST_CACHE_LIFETIME,
	}
	return params
end

function Ground.ProjectToReachableGround(context: any, position: Vector3): Vector3
	local agentHeight = Ground.FiniteNonNegative(Config.AgentParameters.AgentHeight, 5)
	local castLift = math.clamp(agentHeight * 0.25, 1, 2.5)
	local ground = Workspace:Raycast(
		position + Vector3.new(0, castLift, 0),
		Vector3.new(0, -(Ground.FiniteNonNegative(Config.PathGroundCastDistance, 32) + castLift), 0),
		Ground.GetWorldRaycastParams(context)
	)
	return ground and ground.Normal.Y >= 0.45 and ground.Position or position
end

-- Shortens a predicted displacement so the guess never ends inside geometry.
function Ground.ClampPredictionToWorld(context: any, origin: Vector3, prediction: Vector3): Vector3
	if prediction.Magnitude <= 0.1 then
		return prediction
	end
	local hit = Workspace:Raycast(origin, prediction, Ground.GetWorldRaycastParams(context))
	if hit then
		local safeDistance = math.max(0, hit.Distance - Config.AgentParameters.AgentRadius)
		prediction = prediction.Unit * math.min(prediction.Magnitude, safeDistance)
	end
	if prediction.Magnitude <= 0.1 then
		return Vector3.zero
	end
	if context.navigation:CanTraverseBetween(origin, origin + prediction) then
		return prediction
	end
	local low, high = 0, 1
	for _ = 1, 4 do
		local middle = (low + high) * 0.5
		if context.navigation:CanTraverseBetween(origin, origin + prediction * middle) then
			low = middle
		else
			high = middle
		end
	end
	return prediction * low
end

return Ground
