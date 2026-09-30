--!strict
--!optimize 2

-- // Imports

local Chase = require(script.Parent.Chase)
local Config = require(script.Parent.Parent.Config)
local Diagnostics = require(script.Parent.Parent.Diagnostics)
local Ground = require(script.Parent.Ground)

-- // Types

type SearchPoint = {
	position: Vector3,
	key: string,
	nodeId: string?,
	score: number,
}

-- // Constants

local END_REASON_BY_RESULT: {[string]: string} = table.freeze({
	cancelled = "cancelled",
	reacquired = "reacquired",
	investigate = "cue",
}) :: {[string]: string}

-- // Main

local Search = {}

local finiteNonNegative = Ground.FiniteNonNegative
local isFiniteVector3 = Ground.IsFiniteVector3
local horizontal = Ground.Horizontal
local projectToReachableGround = Ground.ProjectToReachableGround

-- // Local Methods

local function getSearchKey(position: Vector3): string
	local quantum = math.max(0.25, finiteNonNegative(Config.SearchVisitedQuantum, 2))
	return string.format(
		"%d:%d:%d",
		math.floor(position.X / quantum + 0.5),
		math.floor(position.Y / quantum + 0.5),
		math.floor(position.Z / quantum + 0.5)
	)
end

local function addSearchPoint(
	queue: {SearchPoint},
	visited: {[string]: number},
	position: Vector3,
	nodeId: string?,
	score: number,
	limit: number
)
	if not isFiniteVector3(position) then
		return
	end
	local key = getSearchKey(position)
	local existingIndex = visited[key]
	if existingIndex then
		local existing = queue[existingIndex]
		if existing and score < existing.score then
			existing.position = position
			existing.nodeId = nodeId
			existing.score = score
		end
		return
	end
	if #queue >= limit then
		return
	end
	visited[key] = #queue + 1
	table.insert(queue, {
		position = position,
		key = key,
		nodeId = nodeId,
		score = score,
	})
end

local function buildSearchQueue(context: any): {SearchPoint}
	local lastSeenPosition: Vector3? = context.perception:GetLastSeenPosition()
	if not lastSeenPosition or not isFiniteVector3(lastSeenPosition) then
		return {}
	end

	local limit = math.clamp(
		math.floor(finiteNonNegative(context.profile.SearchRouteCount, 1)),
		1,
		64
	)
	local candidateLimit = math.min(96, math.max(8, limit * 4))
	local queue: {SearchPoint} = {}
	local visited: {[string]: number} = {}
	addSearchPoint(queue, visited, lastSeenPosition, nil, 0, candidateLimit)
	local trail: Vector3? = context.blackboard.trailPosition
	if trail and isFiniteVector3(trail) then
		addSearchPoint(queue, visited, trail, nil, -3, candidateLimit)
	end

	local velocity: Vector3 = context.perception:GetLastSeenVelocity()
	local flatVelocity = isFiniteVector3(velocity) and horizontal(velocity) or Vector3.zero
	if flatVelocity.Magnitude >= Config.SearchStationarySpeed then
		local predictionDistance = math.clamp(
			flatVelocity.Magnitude * finiteNonNegative(Config.PredictionTime, 0.5),
			0,
			finiteNonNegative(Config.SearchPredictionMaximumDistance, 16)
		)
		local predicted = projectToReachableGround(
			context,
			lastSeenPosition + flatVelocity.Unit * predictionDistance
		)
		addSearchPoint(queue, visited, predicted, nil, -2, candidateLimit)
	end

	local blocker: Instance? = context.perception:GetLastSightBlocker()
	if blocker and blocker:IsA("BasePart") and #queue < candidateLimit then
		local approach = lastSeenPosition - context.rootPart.Position
		local flatApproach = Vector3.new(approach.X, 0, approach.Z)
		local direction = flatApproach.Magnitude > 0.1
			and flatApproach.Unit
			or Vector3.new(0, 0, -1)
		local tangent = Vector3.new(-direction.Z, 0, direction.X)
		for _, side in {-1, 1} do
			local flank = projectToReachableGround(
				context,
				lastSeenPosition + tangent * Config.SearchBlockerFlankDistance * side
			)
			local flankScore = 2
				+ horizontal(flank - context.rootPart.Position).Magnitude * 0.02
			addSearchPoint(queue, visited, flank, nil, flankScore, candidateLimit)
		end
	end

	if context.routeNetwork and #queue < candidateLimit then
		local routeVisited: {[string]: boolean} = {}
		local routeNodes = context.routeNetwork:GetSearchNodes(
			lastSeenPosition,
			candidateLimit - #queue,
			routeVisited
		)
		for _, node in routeNodes do
			local nodeScore = 4
				+ horizontal(node.position - lastSeenPosition).Magnitude * 0.1
				+ horizontal(node.position - context.rootPart.Position).Magnitude * 0.02
			addSearchPoint(queue, visited, node.position, node.id, nodeScore, candidateLimit)
		end
	end
	table.sort(queue, function(first: SearchPoint, second: SearchPoint): boolean
		if first.score == second.score then
			return first.key < second.key
		end
		return first.score < second.score
	end)
	while #queue > limit do
		table.remove(queue)
	end
	return queue
end

local function getInterruption(context: any, isActive: () -> boolean): string?
	if not isActive() then
		return "cancelled"
	end
	if context.perception:GetTarget() then
		return "reacquired"
	end
	if Chase.ShouldInvestigateCue(context, false) then
		return "investigate"
	end
	return nil
end

-- // Public Methods

function Search.Hidden(
	context: any,
	isActive: () -> boolean,
	searchDurationOverride: number?
): string
	local searchStarted = os.clock()
	local requestedDuration = finiteNonNegative(
		searchDurationOverride or context.profile.SearchDuration,
		0
	)
	local searchDuration = math.min(
		requestedDuration,
		finiteNonNegative(Config.PursuitSearchMaximumDuration, requestedDuration)
	)
	local deadline = searchStarted + searchDuration
	local pathFailures = 0
	local maximumPathFailures = math.max(
		1,
		math.floor(finiteNonNegative(context.profile.MaxSearchPathFailures, 1))
	)
	if Chase.ShouldInvestigateCue(context, false) then
		return "investigate"
	end

	local queue = buildSearchQueue(context)
	local searchPoints: {Vector3} = {}
	for _, searchPoint in queue do
		table.insert(searchPoints, searchPoint.position)
	end
	context.blackboard.chaseGoal = nil
	context.blackboard.searchPoints = searchPoints
	local targetPlayer: Player? = context.perception:GetTargetPlayer()
	Diagnostics.Record("searchBegin", {
		targetUserId = targetPlayer and targetPlayer.UserId or nil,
		pointCount = #queue,
		deadline = deadline,
	})
	if #queue == 0 then
		Diagnostics.Record("searchEnd", {reason = "empty", failures = 0})
		return "lost"
	end

	local function endInterrupted(): string?
		local interruption = getInterruption(context, isActive)
		if interruption then
			Diagnostics.Record("searchEnd", {reason = END_REASON_BY_RESULT[interruption], failures = pathFailures})
		end
		return interruption
	end

	for searchIndex, searchPoint in queue do
		if os.clock() >= deadline
			or pathFailures >= maximumPathFailures
		then
			break
		end
		context.blackboard.searchIndex = searchIndex

		local token = context.navigation:NewToken()
		local arrived, result = context.navigation:FollowPath(
			searchPoint.position,
			token,
			function()
				return isActive()
					and context.perception:GetTarget() == nil
					and not Chase.ShouldInvestigateCue(context, false)
					and os.clock() < deadline
			end,
			context.serverLagging
		)
		if not arrived and (result == "noPath" or result == "stuck") then
			pathFailures += 1
		end

		local interruption = endInterrupted()
		if interruption then
			return interruption
		end
		if pathFailures >= maximumPathFailures then
			break
		end

		if arrived then
			local pauseDeadline = math.min(
				os.clock() + Config.SearchPauseDuration,
				deadline
			)
			while os.clock() < pauseDeadline do
				interruption = endInterrupted()
				if interruption then
					return interruption
				end
				task.wait(0.1)
			end
		end
	end

	local reason = pathFailures >= maximumPathFailures
		and "failureCap"
		or (os.clock() >= deadline and "deadline" or "exhausted")
	Diagnostics.Record("searchEnd", {reason = reason, failures = pathFailures})
	return "lost"
end

return Search
