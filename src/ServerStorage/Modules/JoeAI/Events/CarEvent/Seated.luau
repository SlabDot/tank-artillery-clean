--!optimize 2

-- // Roblox Services

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

-- // Imports

local CarCurve = require(ReplicatedStorage.SharedModules.JoeCarCurve)
local Config = require(script.Parent.Parent.Parent.Config)
local Replication = require(script.Parent.Parent.Parent.Replication)
local OnFoot = require(script.Parent.OnFoot)
local Session = require(script.Parent.Session)

-- // Types

type CarSegment = CarCurve.Segment

type DriveResult = {
	completed: boolean,
	interrupted: boolean,
	nextIndex: number,
}

type SeatedStep = "done" | "retry" | "abort"

-- // Main

local Seated = {}

local waitWhileActive = Session.WaitWhileActive
local setPhase = Session.SetPhase

-- // Local Methods

local function createCarWeld(rootPart: BasePart, seatPoint: BasePart): WeldConstraint
	local weld = Instance.new("WeldConstraint")
	weld.Name = "JoeCarWeld"
	weld.Part0 = rootPart
	weld.Part1 = seatPoint
	weld.Parent = rootPart
	Session.SetServerOwner(rootPart)
	Session.SetServerOwner(seatPoint)
	return weld
end

local function playDoorSounds(isActive: () -> boolean, closeDelay: number)
	task.spawn(function()
		if not waitWhileActive(0.2, isActive) then
			return
		end
		Replication.Cue("car/doorOpen")
		if not waitWhileActive(closeDelay, isActive) then
			return
		end
		Replication.Cue("car/doorClose")
	end)
end

local function driveSegments(session: any, segments: {CarSegment}, startIndex: number): DriveResult
	local context = session.context
	local simulationPart: BasePart = session.simulationPart
	local clientSegments: {CarSegment} = {}
	local totalDuration = 0
	for index = startIndex, #segments do
		local segment = segments[index]
		table.insert(clientSegments, segment)
		totalDuration += segment.Duration
	end
	Replication.SetEvent("CAR", "driving", totalDuration, {
		Part = session.carPart,
		Sound = session.sounds.kaput_running2,
		Origin = simulationPart.CFrame,
		JoeOffset = simulationPart.CFrame:ToObjectSpace(context.rootPart.CFrame),
		Segments = clientSegments,
	})

	for index = startIndex, #segments do
		local segment = segments[index]
		local simulationTween = TweenService:Create(
			simulationPart,
			TweenInfo.new(segment.Duration, Enum.EasingStyle.Linear),
			{CFrame = segment.CFrame}
		)
		session.driveTween = simulationTween
		simulationTween:Play()
		local active, interrupted = Session.WaitInterruptible(segment.Duration, session.isActive, function()
			return Session.HasSeatedThreat(session)
		end)
		simulationTween:Cancel()
		simulationTween:Destroy()
		session.driveTween = nil
		if not active then
			return {
				completed = false,
				interrupted = false,
				nextIndex = index,
			}
		end

		simulationPart.CFrame = segment.CFrame
		Session.SetServerOwner(simulationPart)
		if interrupted then
			return {
				completed = false,
				interrupted = true,
				nextIndex = index + 1,
			}
		end
	end

	return {
		completed = true,
		interrupted = false,
		nextIndex = #segments + 1,
	}
end

local function handleSeatedThreat(session: any): boolean
	Replication.Cue("car/stop")
	if not Seated.ExitCar(session, true) then
		return false
	end

	local threatResult = OnFoot.ResolveThreats(session)
	if threatResult == "cancelled" then
		return false
	end

	Session.RestoreOnFootState(session)
	if not OnFoot.ReturnToCar(session) then
		return false
	end
	if not Seated.EnterCar(session) then
		return false
	end
	return waitWhileActive(Config.CarInterruptCooldown, session.isActive)
end

-- Waits in the seat; a threat makes Joe get out, deal with it, and come back to retry.
local function waitSeated(session: any, duration: number): SeatedStep
	local active, interrupted = Session.WaitInterruptible(duration, session.isActive, function()
		return Session.HasSeatedThreat(session)
	end)
	if not active then
		return "abort"
	end
	if not interrupted then
		return "done"
	end
	if handleSeatedThreat(session) then
		return "retry"
	end
	return "abort"
end

local function soundLength(sound: Sound): number
	return sound.TimeLength > 0 and sound.TimeLength or 1.5
end

-- // Public Methods

function Seated.EnterCar(session: any): boolean
	local context = session.context
	setPhase(session, "entering")
	context.navigation:Cancel()
	context.humanoid:MoveTo(context.rootPart.Position)
	context.humanoid.WalkSpeed = 0
	context.humanoid.AutoRotate = false
	context.presentation:SetCarAnimationLocked(true)
	context.rig:PivotTo(Session.GetExitCFrame(session))
	session.carWeld = createCarWeld(context.rootPart, session.simulationPart)
	context.perception:SetVisionExclusions({session.car})

	context.presentation:StopCurrent(0)
	local enterTrack = context.presentation:Play("CarEnter", 0)
	playDoorSounds(session.isActive, 1.5)
	if not waitWhileActive(enterTrack.Length > 0 and enterTrack.Length or 1, session.isActive) then
		return false
	end
	enterTrack:Stop(0)
	context.presentation:Play("CarIdle", 0)
	setPhase(session, "seated")
	return true
end

function Seated.ExitCar(session: any, forPursuit: boolean?): boolean
	local context = session.context
	local isActive = session.isActive
	setPhase(session, "exiting")
	Session.StopEngine()

	if forPursuit then
		Session.EnsureGarageOpen(session)
	end

	context.navigation:Cancel()
	context.presentation:StopCurrent(0)
	local exitTrack = context.presentation:Play("CarExit", 0)
	playDoorSounds(isActive, 1.1)
	if not waitWhileActive(exitTrack.Length > 0 and exitTrack.Length or 1, isActive) then
		return false
	end
	exitTrack:Stop(0)

	if session.carWeld then
		session.carWeld:Destroy()
		session.carWeld = nil
	end

	context.rig:PivotTo(Session.GetExitCFrame(session))
	RunService.Heartbeat:Wait()
	Session.RestoreOnFootState(session)

	if forPursuit and isActive() then
		context.rig:PivotTo(Session.GetPursuitEgressCFrame(session))
		RunService.Heartbeat:Wait()
		Session.RestoreOnFootState(session)
	end

	setPhase(session, "onFoot")
	return isActive()
end

function Seated.RunEngineStart(session: any, includeFailure: boolean): boolean
	local sounds = session.sounds
	setPhase(session, "engineStart")
	while session.isActive() do
		if includeFailure then
			Replication.Cue("car/startFailed")
			local step = waitSeated(session, soundLength(sounds.kaput_startFailed))
			if step == "abort" then
				return false
			elseif step == "retry" then
				continue
			end

			session.context.presentation:GetSound("angry"):Play()
			step = waitSeated(session, 2)
			if step == "abort" then
				return false
			elseif step == "retry" then
				continue
			end
		end

		Replication.Cue("car/start")
		local step = waitSeated(session, soundLength(sounds.kaput_start))
		if step == "abort" then
			return false
		elseif step == "retry" then
			continue
		end

		Replication.Cue("car/running", nil, true)
		step = waitSeated(session, includeFailure and 2 or 1)
		if step == "abort" then
			return false
		elseif step == "retry" then
			continue
		end
		return true
	end
	return false
end

function Seated.RunDrive(session: any, segments: {CarSegment}): boolean
	setPhase(session, "driving")
	local nextIndex = 1
	while nextIndex <= #segments and session.isActive() do
		local result = driveSegments(session, segments, nextIndex)
		nextIndex = result.nextIndex
		Session.StopEngine()
		if result.completed then
			Replication.Cue("car/stop")
			return true
		end
		if not result.interrupted then
			return false
		end
		if not handleSeatedThreat(session) then
			return false
		end
		if not Seated.RunEngineStart(session, false) then
			return false
		end
	end
	return session.isActive()
end

return Seated
