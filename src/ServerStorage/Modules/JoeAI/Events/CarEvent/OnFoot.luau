--!optimize 2

-- // Imports

local Config = require(script.Parent.Parent.Parent.Config)
local Jumpscare = require(script.Parent.Parent.Parent.Jumpscare)
local Pursuit = require(script.Parent.Parent.Parent.Pursuit)
local Session = require(script.Parent.Session)

-- // Main

local OnFoot = {}

local hasOnFootThreat = Session.HasOnFootThreat
local restoreOnFootState = Session.RestoreOnFootState
local setPhase = Session.SetPhase

-- // Local Methods

local function getCarApproachPosition(session: any): Vector3
	local context = session.context
	local distance = Config.CarReturnApproachDistance
	local exitCFrame = Session.GetExitCFrame(session)
	local exitPosition = exitCFrame.Position
	local candidates: {Vector3} = {
		exitPosition + exitCFrame.RightVector * distance,
		exitPosition - exitCFrame.RightVector * distance,
		exitPosition + exitCFrame.LookVector * distance,
		exitPosition - exitCFrame.LookVector * distance,
		exitPosition,
	}
	local closestPosition = exitPosition
	local closestDistance = math.huge
	for _, candidate in candidates do
		if context.navigation:ComputePath(candidate) then
			local candidateDistance = (context.rootPart.Position - candidate).Magnitude
			if candidateDistance < closestDistance then
				closestDistance = candidateDistance
				closestPosition = candidate
			end
		end
	end
	return closestPosition
end

local function isNearCar(session: any): boolean
	local exitPosition = Session.GetExitCFrame(session).Position
	return (session.context.rootPart.Position - exitPosition).Magnitude <= Config.CarReturnArrivalRadius
end

-- // Public Methods

function OnFoot.ResolveThreats(session: any): string
	local context = session.context
	local isActive = session.isActive
	setPhase(session, "pursuing")

	while isActive() do
		if not hasOnFootThreat(session) then
			context.perception:ClearCues()
			restoreOnFootState(session)
			return "clear"
		end

		local result, target = Pursuit.Run(context, isActive)

		if result == "cancelled" then
			restoreOnFootState(session)
			return "cancelled"
		end

		if result == "caught" and target then
			Jumpscare.Run(context, target, isActive)
			context.perception:ForgetTarget()
			context.perception:ClearCues()
			restoreOnFootState(session)
			return isActive() and "killed" or "cancelled"
		end

		if result == "lost" or result == "unreachable" then
			context.perception:ForgetTarget()
			restoreOnFootState(session)
			return "lost"
		end

		if result == "investigate" then
			context.perception:ForgetTarget()
			context.perception:ClearCues()
			restoreOnFootState(session)
			return "investigated"
		end

		restoreOnFootState(session)
		return "clear"
	end

	restoreOnFootState(session)
	return "cancelled"
end

function OnFoot.ReturnToCar(session: any): boolean
	local context = session.context
	local isActive = session.isActive
	setPhase(session, "returning")
	restoreOnFootState(session)

	local attempts = 0
	while attempts < Config.CarReturnMaxAttempts and isActive() do
		if hasOnFootThreat(session) then
			local threatResult = OnFoot.ResolveThreats(session)
			if threatResult == "cancelled" then
				return false
			end
			setPhase(session, "returning")
			restoreOnFootState(session)
			continue
		end

		if isNearCar(session) then
			context.perception:ClearCues()
			return true
		end

		setPhase(session, "returning")
		local approachPosition = getCarApproachPosition(session)
		local token = context.navigation:NewToken()
		local arrived = context.navigation:FollowPath(
			approachPosition,
			token,
			function()
				return isActive() and not hasOnFootThreat(session)
			end,
			context.serverLagging
		)
		if hasOnFootThreat(session) then
			continue
		end
		if arrived or isNearCar(session) then
			context.perception:ClearCues()
			return true
		end
		attempts += 1
		restoreOnFootState(session)
		task.wait(0.05)
	end

	restoreOnFootState(session)
	return false
end

function OnFoot.WalkWithAwareness(session: any, targetPosition: Vector3): boolean
	local context = session.context
	local isActive = session.isActive
	while isActive() do
		if hasOnFootThreat(session) then
			local threatResult = OnFoot.ResolveThreats(session)
			if threatResult == "cancelled" then
				return false
			end
			continue
		end

		setPhase(session, "stage")
		restoreOnFootState(session)
		local token = context.navigation:NewToken()
		local arrived = context.navigation:FollowPath(
			targetPosition,
			token,
			function()
				return isActive() and not hasOnFootThreat(session)
			end,
			context.serverLagging
		)
		if hasOnFootThreat(session) then
			continue
		end
		return arrived
	end
	return false
end

return OnFoot
