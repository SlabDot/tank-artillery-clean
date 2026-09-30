--!strict
--!optimize 2

-- // Imports

local Config = require(script.Parent.Parent.Config)
local DynamicConfig: any = Config
local Diagnostics = require(script.Parent.Parent.Diagnostics)
local Ground = require(script.Parent.Ground)
local Types = require(script.Parent.Parent.Types)

-- // Types

type InvestigationCue = Types.InvestigationCue
type TargetSnapshot = Types.TargetSnapshot

-- // Constants

local CHASE_GOAL_CACHE_LIFETIME = 0.12

-- // Main

local Chase = {}

local finiteNonNegative = Ground.FiniteNonNegative
local isFiniteVector3 = Ground.IsFiniteVector3
local horizontal = Ground.Horizontal
local projectToReachableGround = Ground.ProjectToReachableGround
local clampPredictionToWorld = Ground.ClampPredictionToWorld

-- // Local Methods

local function solveInterceptTime(
	relativePosition: Vector3,
	targetVelocity: Vector3,
	pursuerSpeed: number
): number?
	local a = targetVelocity:Dot(targetVelocity) - pursuerSpeed * pursuerSpeed
	local b = 2 * relativePosition:Dot(targetVelocity)
	local c = relativePosition:Dot(relativePosition)
	if math.abs(a) < 1e-5 then
		if math.abs(b) < 1e-5 then
			return nil
		end
		local time = -c / b
		return time > 0 and time or nil
	end
	local discriminant = b * b - 4 * a * c
	if discriminant < 0 then
		return nil
	end
	local root = math.sqrt(discriminant)
	local first = (-b - root) / (2 * a)
	local second = (-b + root) / (2 * a)
	if first > 0 and second > 0 then
		return math.min(first, second)
	end
	if first > 0 then
		return first
	end
	return second > 0 and second or nil
end

local function getChaseDestination(
	context: any,
	targetPosition: Vector3,
	estimatedVelocity: Vector3
): Vector3
	if not isFiniteVector3(targetPosition) then
		return context.rootPart.Position
	end
	local velocity = isFiniteVector3(estimatedVelocity) and horizontal(estimatedVelocity) or Vector3.zero
	if velocity.Magnitude <= 1 then
		return projectToReachableGround(context, targetPosition)
	end

	local relativePosition = horizontal(targetPosition - context.rootPart.Position)
	local pursuerSpeed = math.max(
		1,
		finiteNonNegative(
			context.humanoid.WalkSpeed,
			finiteNonNegative(context.profile.ChaseWalkSpeed, 16)
		)
	)
	local fallbackTime = finiteNonNegative(Config.ChasePredictionTime, 0.35)
	local maximumTime = math.max(
		fallbackTime,
		finiteNonNegative(DynamicConfig.ChaseMaximumInterceptTime, fallbackTime * 2.5)
	)
	local interceptTime = solveInterceptTime(relativePosition, velocity, pursuerSpeed)
	local predictionTime = math.clamp(interceptTime or fallbackTime, 0, maximumTime)
	local prediction = velocity * predictionTime
	local maximumDistance = finiteNonNegative(Config.ChaseMaxPredictionDistance, 12)
	if prediction.Magnitude > maximumDistance then
		prediction = prediction.Unit * maximumDistance
	end

	prediction = clampPredictionToWorld(context, targetPosition, prediction)
	-- Always steer toward walkable ground. Raw root height made Joe jump at
	-- walls and ledges instead of routing to stairs or another valid way up.
	local actualGround = projectToReachableGround(context, targetPosition)
	local predictedGround = projectToReachableGround(context, targetPosition + prediction)
	if math.abs(predictedGround.Y - actualGround.Y) > 1.5
		or not context.navigation:CanTraverseBetween(actualGround, predictedGround, false) then
		return actualGround
	end
	return predictedGround
end

-- Sight lost behind a wall, pillar or door does not end the chase: for a short
-- memory window Joe keeps running to where the player is predicted to be,
-- extrapolated along the last seen velocity and clamped so the guess never
-- crosses geometry. Regaining sight inside the window resumes seamlessly.
local function hasOcclusionMemory(context: any): boolean
	local lastSeenAt: number = context.perception:GetLastSeenAt()
	return lastSeenAt > 0
		and context.perception:GetLastSeenPosition() ~= nil
		and os.clock() - lastSeenAt <= finiteNonNegative(Config.ChaseOcclusionMemoryDuration, 0)
end

-- The real position, read through the registry so a concealed player never leaks, is tracked
-- for ChaseTrailDuration after sight is lost; after that Joe commits to the last trail point.
local function getTrailPosition(context: any): Vector3?
	local blackboard = context.blackboard
	local player: Player? = context.perception:GetTargetPlayer()
	local elapsed = os.clock() - context.perception:GetLastSeenAt()
	if player and elapsed <= finiteNonNegative(Config.ChaseTrailDuration, 0) then
		local snapshot: TargetSnapshot? = context.perception:GetSnapshot(player)
		if snapshot and isFiniteVector3(snapshot.position) then
			blackboard.trailPosition = projectToReachableGround(context, snapshot.position)
		end
	end
	return blackboard.trailPosition
end

local function getOccludedPrediction(context: any): Vector3?
	if not hasOcclusionMemory(context) then
		return nil
	end
	local trail = getTrailPosition(context)
	if trail then
		return trail
	end
	local lastSeenPosition: Vector3 = context.perception:GetLastSeenPosition()
	if not isFiniteVector3(lastSeenPosition) then
		return nil
	end

	local elapsed = os.clock() - context.perception:GetLastSeenAt()
	local velocity: Vector3 = context.perception:GetLastSeenVelocity()
	local flatVelocity = isFiniteVector3(velocity) and horizontal(velocity) or Vector3.zero
	local predictionTime = math.min(elapsed, finiteNonNegative(Config.ChaseOcclusionPredictionTime, 0))
	local prediction = flatVelocity * predictionTime
	local maximumDistance = finiteNonNegative(Config.ChaseOcclusionMaximumPredictionDistance, 12)
	if prediction.Magnitude > maximumDistance then
		prediction = prediction.Unit * maximumDistance
	end

	prediction = clampPredictionToWorld(context, lastSeenPosition, prediction)
	return projectToReachableGround(context, lastSeenPosition + prediction)
end

local function getChaseApproach(
	context: any,
	targetGround: Vector3
): Vector3
	local offset = context.rootPart.Position - targetGround
	local base = Vector3.new(offset.X, 0, offset.Z)
	base = base.Magnitude > 0.1 and base.Unit or Vector3.new(0, 0, -1)
	local radius = math.max(
		Config.AgentParameters.AgentRadius * 1.5,
		Config.CatchRange - Config.WaypointArrivalRadius - 0.75
	)
	local best: Vector3? = nil
	local bestScore = math.huge

	-- Prefer a catch-range approach on the target's floor. Sweeping both sides
	-- avoids choosing the floor below a ledge or a point inside a locker/wall.
	for _, angle in {0, math.pi / 4, -math.pi / 4, math.pi / 2, -math.pi / 2, math.pi * 0.75, -math.pi * 0.75, math.pi} do
		local cosine, sine = math.cos(angle), math.sin(angle)
		local direction = Vector3.new(
			base.X * cosine - base.Z * sine,
			0,
			base.X * sine + base.Z * cosine
		)
		local candidate = projectToReachableGround(context, targetGround + direction * radius)
		if math.abs(candidate.Y - targetGround.Y) <= Config.WaypointVerticalTolerance
			and context.navigation:CanTraverseBetween(targetGround, candidate, true) then
			local flat = Vector3.new(
				candidate.X - context.rootPart.Position.X,
				0,
				candidate.Z - context.rootPart.Position.Z
			)
			local score = flat.Magnitude + math.abs(angle) * 0.1
			if score < bestScore then
				bestScore = score
				best = candidate
			end
		end
	end
	return best or targetGround
end

-- // Public Methods

function Chase.ShouldInvestigateCue(context: any, visible: boolean): boolean
	local cue: InvestigationCue? = context.perception:GetInvestigationCue()
	if not cue then
		return false
	end
	if cue.kind == "visual" then
		return not visible
	end
	if context.difficulty == "Easy" then
		return true
	end
	if context.difficulty == "Medium" then
		return not visible
	end
	return false
end

function Chase.Visible(
	context: any,
	isActive: () -> boolean
): (string, TargetSnapshot?)
	local caughtTarget: TargetSnapshot? = nil
	local diverted = false
	local targetLost = false
	local occludedSince: number? = nil
	local cachedAt = 0
	local cachedTargetPosition: Vector3? = nil
	local cachedApproach: Vector3? = nil
	local cachedDestination: Vector3? = nil
	local smoothedVelocity = Vector3.zero
	context.blackboard.trailPosition = nil
	local velocityInitialized = false
	local lastVelocitySampleAt = os.clock()

	-- A nil velocity means the position is already a prediction (occluded
	-- target) and must not be extrapolated a second time.
	local function getCachedGoals(targetPosition: Vector3, targetVelocity: Vector3?): (Vector3, Vector3)
		local now = os.clock()
		local movementThreshold = math.max(
			0.5,
			finiteNonNegative(Config.ChaseRepathDistance, 2) * 0.25
		)
		if cachedApproach
			and cachedDestination
			and cachedTargetPosition
			and now - cachedAt < CHASE_GOAL_CACHE_LIFETIME
			and (targetPosition - cachedTargetPosition).Magnitude < movementThreshold
		then
			return cachedApproach, cachedDestination
		end

		local destination: Vector3
		if targetVelocity then
			local sampleVelocity = isFiniteVector3(targetVelocity)
				and horizontal(targetVelocity)
				or Vector3.zero
			local sampleDelta = math.max(now - lastVelocitySampleAt, 1 / 60)
			lastVelocitySampleAt = now
			if not velocityInitialized then
				smoothedVelocity = sampleVelocity
				velocityInitialized = true
			else
				local response = finiteNonNegative(DynamicConfig.ChaseVelocitySmoothing, 8)
				local alpha = 1 - math.exp(-response * sampleDelta)
				smoothedVelocity = smoothedVelocity:Lerp(sampleVelocity, math.clamp(alpha, 0, 1))
			end
			destination = getChaseDestination(context, targetPosition, smoothedVelocity)
		else
			destination = projectToReachableGround(context, targetPosition)
		end
		local approach = getChaseApproach(context, destination)
		context.blackboard.chaseGoal = destination
		context.blackboard.occluded = targetVelocity == nil
		context.blackboard.searchPoints = nil
		cachedAt = now
		cachedTargetPosition = targetPosition
		cachedApproach = approach
		cachedDestination = destination
		return approach, destination
	end

	-- Live goals while the target is visible; predicted goals while it is briefly
	-- hidden behind something; nil once the occlusion memory has run out.
	local function resolveGoals(): (Vector3?, Vector3?)
		local current: TargetSnapshot? = context.perception:GetTarget()
		if current then
			context.blackboard.trailPosition = nil
			if occludedSince then
				Diagnostics.Record("chaseReacquired", {
					occludedFor = os.clock() - occludedSince,
					distance = (context.rootPart.Position - current.position).Magnitude,
				})
				occludedSince = nil
			end
			return getCachedGoals(current.position, current.velocity)
		end

		local predicted = getOccludedPrediction(context)
		if not predicted then
			targetLost = true
			return nil, nil
		end
		if not occludedSince then
			occludedSince = os.clock()
			Diagnostics.Record("chaseOccluded", {
				predicted = predicted,
				blocker = context.perception:GetLastSightBlocker(),
			})
		end
		return getCachedGoals(predicted, nil)
	end

	local function chaseIsActive(): boolean
		if not isActive() then
			return false
		end

		local current: TargetSnapshot? = context.perception:GetTarget()
		if not current then
			if hasOcclusionMemory(context) then
				return true
			end
			targetLost = true
			return false
		end
		if Chase.ShouldInvestigateCue(context, true) then
			diverted = true
			return false
		end
		if (context.rootPart.Position - current.position).Magnitude <= Config.CatchRange
			and context.perception:HasClearSight(current)
		then
			caughtTarget = current
			return false
		end
		return true
	end

	if not chaseIsActive() then
		if caughtTarget then
			return "caught", caughtTarget
		end
		if diverted then
			return "investigate", nil
		end
		return targetLost and "hidden" or "cancelled", nil
	end

	local token = context.navigation:NewToken()
	local arrived, result = context.navigation:FollowTarget(
		function(): Vector3?
			local _, destination = resolveGoals()
			return destination
		end,
		token,
		chaseIsActive,
		context.serverLagging,
		{
			getAlternatePosition = function(): Vector3?
				local approach = resolveGoals()
				return approach
			end,
			replanDistance = Config.ChaseRepathDistance,
			replanInterval = Config.ChaseRepathInterval,
			maxFailures = Config.ChasePathFailureLimit,
		}
	)

	if caughtTarget then
		return "caught", caughtTarget
	end
	if diverted then
		return "investigate", nil
	end
	if not isActive() then
		return "cancelled", nil
	end

	local current: TargetSnapshot? = context.perception:GetTarget()
	if targetLost or not current then
		return "hidden", nil
	end
	if (context.rootPart.Position - current.position).Magnitude <= Config.CatchRange
		and context.perception:HasClearSight(current)
	then
		return "caught", current
	end
	Diagnostics.Record("chasePathFailure", {
		arrived = arrived,
		result = result,
		target = current.position,
		distance = (context.rootPart.Position - current.position).Magnitude,
	})
	return "failed", nil
end

return Chase
