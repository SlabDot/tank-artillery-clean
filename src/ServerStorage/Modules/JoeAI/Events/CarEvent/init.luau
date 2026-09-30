--!optimize 2

-- // Roblox Services

local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- // Imports

local CarCurve = require(ReplicatedStorage.SharedModules.JoeCarCurve)
local Config = require(script.Parent.Parent.Config)
local OnFoot = require(script.OnFoot)
local Seated = require(script.Seated)
local Session = require(script.Session)

-- // Constants

local STAGE_IDLE_SECONDS = 2.5

-- // Main

local CarEvent = {}

-- // Local Methods

local function idleAtStage(session: any): boolean
	local context = session.context
	local isActive = session.isActive
	local idleElapsed = 0
	local stageSeconds = context.blackboard.tripAwaySeconds or STAGE_IDLE_SECONDS
	context.blackboard.tripAwaySeconds = nil
	context.humanoid.WalkSpeed = 0
	while idleElapsed < stageSeconds and isActive() do
		if Session.HasOnFootThreat(session) then
			local threatResult = OnFoot.ResolveThreats(session)
			if threatResult == "cancelled" then
				return false
			end
			context.humanoid.WalkSpeed = 0
			idleElapsed = 0
		else
			task.wait(0.1)
			idleElapsed += 0.1
		end
	end
	return isActive()
end

local function runTrip(session: any): boolean
	local context = session.context
	local isActive = session.isActive
	if not isActive() then
		return false
	end
	session.simulationPart.CFrame = session.simulationInitialCFrame
	Session.SetPhase(session, "starting")
	if not Seated.EnterCar(session) then
		return false
	end

	Session.TweenGarage(session, true)
	if not Seated.RunEngineStart(session, true) then
		return false
	end

	local forwardSegments = CarCurve.BuildForward(session.simulationPart.CFrame, session.waypoints)
	if not Seated.RunDrive(session, forwardSegments) then
		return false
	end
	if not Seated.ExitCar(session, false) then
		return false
	end

	Session.SetPhase(session, "stage")
	if not OnFoot.WalkWithAwareness(session, session.stagePoint.Position) then
		return false
	end
	if not idleAtStage(session) then
		return false
	end

	context.humanoid.WalkSpeed = Config.RoamWalkSpeed
	if not OnFoot.ReturnToCar(session) then
		return false
	end
	if not Seated.EnterCar(session) then
		return false
	end
	if not Session.WaitWhileActive(Config.CarInterruptCooldown, isActive) then
		return false
	end
	if not Seated.RunEngineStart(session, false) then
		return false
	end

	local reverseSegments = CarCurve.BuildReverse(
		session.simulationPart.CFrame,
		session.waypoints,
		session.garageParkedCFrame
	)
	if not Seated.RunDrive(session, reverseSegments) then
		return false
	end

	Session.TweenGarage(session, false)
	if not Seated.ExitCar(session, false) then
		return false
	end

	Session.SetPhase(session, "complete")
	return isActive()
end

-- // Public Methods

function CarEvent.Run(context: any, isContextActive: () -> boolean): boolean
	local session = Session.new(context, isContextActive)
	local succeeded, completed = xpcall(runTrip, debug.traceback, session)
	Session.Cleanup(session)
	if not succeeded then
		error(completed, 0)
	end
	return completed
end

return CarEvent
