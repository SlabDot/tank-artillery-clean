--!strict
--!optimize 2

-- // Imports

local Chase = require(script.Chase)
local Config = require(script.Parent.Config)
local Ground = require(script.Ground)
local Replication = require(script.Parent.Replication)
local Search = require(script.Search)
local Types = require(script.Parent.Types)

-- // Types

type PursuitResult = Types.PursuitResult
type TargetSnapshot = Types.TargetSnapshot

-- // Main

local Pursuit = {}

local finiteNonNegative = Ground.FiniteNonNegative

-- // Local Methods

local function getRetryDelay(consecutiveChaseFailures: number): number
	local baseDelay = math.max(
		0.05,
		finiteNonNegative(Config.ChaseNoPathRetryDelay, 0.1)
	)
	local maximumDelay = math.max(
		baseDelay,
		finiteNonNegative(Config.ChaseRepathInterval, 0.25) * 2,
		0.5
	)
	return math.min(
		baseDelay * (2 ^ math.min(consecutiveChaseFailures - 1, 3)),
		maximumDelay
	)
end

-- // Public Methods

function Pursuit.Run(
	context: any,
	isActive: () -> boolean,
	searchDurationOverride: number?
): (PursuitResult, TargetSnapshot?)
	context.humanoid.AutoRotate = true
	context.humanoid.WalkSpeed = context.profile.ChaseWalkSpeed
	context.presentation:SetEmotion("angry")
	context.presentation:Play("Run", 0)
	local angrySound: Sound? = context.presentation:GetSound("angry")
	if angrySound and not angrySound.IsPlaying then
		angrySound:Play()
	end
	Replication.Cue("angry")

	local consecutiveChaseFailures = 0
	local unreachableSince: number? = nil
	while isActive() do
		local visibleResult, caughtTarget = Chase.Visible(context, isActive)
		if visibleResult == "caught" then
			return "caught", caughtTarget
		end
		if visibleResult == "investigate" then
			return "investigate", nil
		end
		if visibleResult == "cancelled" then
			return "cancelled", nil
		end
		if visibleResult == "failed" then
			consecutiveChaseFailures += 1
			-- Stay in this pursuit while the same target is visible. Returning
			-- to roaming replayed the red-head/angry cycle at tight obstacles.
			local visibleTarget = context.perception:GetTarget()
			if visibleTarget then
				local stuckSince = unreachableSince or os.clock()
				unreachableSince = stuckSince
				if os.clock() - stuckSince >= Config.ChaseUnreachableGiveUpDuration then
					return "unreachable", visibleTarget
				end
				local retryAt = os.clock() + getRetryDelay(consecutiveChaseFailures)
				while os.clock() < retryAt do
					if not isActive() then
						return "cancelled", nil
					end
					if not context.perception:GetTarget() then
						break
					end
					task.wait(math.max(0, math.min(0.1, retryAt - os.clock())))
				end
				if context.perception:GetTarget() then
					continue
				end
			end
		else
			consecutiveChaseFailures = 0
			unreachableSince = nil
		end

		local searchResult = Search.Hidden(context, isActive, searchDurationOverride)
		if searchResult == "reacquired" then
			continue
		end
		if searchResult == "investigate" then
			return "investigate", nil
		end
		if searchResult == "lost" then
			return "lost", nil
		end
		return "cancelled", nil
	end

	return "cancelled", nil
end

return Pursuit
