--!optimize 2

-- // Roblox Services

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

-- // Imports

local Config = require(script.Parent.Parent.Parent.Config)
local Replication = require(script.Parent.Parent.Parent.Replication)

-- // Constants

local GARAGE_OPEN_CFRAME = CFrame.new(-25.875, 30.395, 175.75) * CFrame.Angles(math.rad(90), 0, 0)
local GARAGE_PARKED_CFRAME = CFrame.new(-13.369, 18.157, 191.554) * CFrame.Angles(0, math.rad(180), 0)
local GARAGE_TWEEN_INFO = TweenInfo.new(2, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)

-- // Main

local Session = {}

-- // Local Methods

local function getSortedWaypoints(folder: Instance): {BasePart}
	local indexed: {{part: BasePart, index: number}} = {}
	for _, child in folder:GetChildren() do
		if child:IsA("BasePart") then
			local index = tonumber(child.Name)
			if index then
				table.insert(indexed, {
					part = child,
					index = index,
				})
			end
		end
	end

	table.sort(indexed, function(left: {part: BasePart, index: number}, right: {part: BasePart, index: number})
		return left.index < right.index
	end)

	local waypoints: {BasePart} = table.create(#indexed)
	for index, data in indexed do
		waypoints[index] = data.part
	end
	return waypoints
end

-- The garage door lives with the interior room folders, not in the car event folder, and is
-- named for a human rather than for this lookup. Resolve it by search so a re-parent or a
-- rename does not take the whole event down with it.
local function resolveGarageHinge(data: Instance): BasePart
	local door = data:FindFirstChild("garage_door")
		or Workspace:FindFirstChild("garage_door", true)
		or Workspace:FindFirstChild("Garage Door", true)
	local hinge = door and door:FindFirstChild("HINGE")
	assert(hinge and hinge:IsA("BasePart"), "Joe garage hinge missing")
	return hinge
end

local function destroyTween(tween: Tween?)
	if tween then
		tween:Cancel()
		tween:Destroy()
	end
end

-- // Public Methods

function Session.new(context: any, isContextActive: () -> boolean): any
	local data = Workspace.House.EventSpecials.CAR
	assert(data:IsA("Folder"), "Joe car event folder missing")
	local car = data.theCar
	local carPart = car.CarPart
	local simulationPart = data.CarPartServerTween
	local exitPoint = car.exit_point
	local pathFolder = data.path
	local stagePoint = data.stage2point
	local garageHinge = resolveGarageHinge(data)
	assert(car:IsA("Model"), "Joe car model missing")
	assert(carPart:IsA("BasePart"), "Joe car main part missing")
	assert(simulationPart:IsA("BasePart"), "Joe car simulation part missing")
	assert(exitPoint:IsA("BasePart"), "Joe car exit point missing")
	assert(pathFolder:IsA("Model") or pathFolder:IsA("Folder"), "Joe car path missing")
	assert(stagePoint:IsA("BasePart"), "Joe car stage point missing")
	assert(garageHinge:IsA("BasePart"), "Joe garage hinge missing")

	local session = {
		context = context,
		running = true,
		car = car,
		carPart = carPart,
		simulationPart = simulationPart,
		stagePoint = stagePoint,
		garageHinge = garageHinge,
		sounds = carPart.sounds,
		garageClosedCFrame = garageHinge.CFrame,
		garageParkedCFrame = GARAGE_PARKED_CFRAME,
		carInitialCFrame = carPart.CFrame,
		simulationInitialCFrame = carPart.CFrame,
		exitOffset = carPart.CFrame:ToObjectSpace(exitPoint.CFrame),
		waypoints = getSortedWaypoints(pathFolder),
		garageTween = nil :: Tween?,
		driveTween = nil :: Tween?,
		carWeld = nil :: WeldConstraint?,
		isActive = nil :: any,
	}
	session.isActive = function(): boolean
		return session.running and isContextActive()
	end
	return session
end

function Session.WaitWhileActive(duration: number, isActive: () -> boolean): boolean
	local deadline = os.clock() + duration
	while os.clock() < deadline do
		if not isActive() then
			return false
		end
		task.wait(math.min(0.05, math.max(deadline - os.clock(), 0)))
	end
	return isActive()
end

function Session.WaitInterruptible(
	duration: number,
	isActive: () -> boolean,
	shouldInterrupt: () -> boolean
): (boolean, boolean)
	local deadline = os.clock() + duration
	local interrupted = false
	while os.clock() < deadline do
		if not isActive() then
			return false, interrupted
		end
		if shouldInterrupt() then
			interrupted = true
		end
		task.wait(math.min(0.05, math.max(deadline - os.clock(), 0)))
	end
	return isActive(), interrupted
end

function Session.SetServerOwner(part: BasePart)
	pcall(function()
		part:SetNetworkOwner(nil)
	end)
end

function Session.HasSeatedThreat(session: any): boolean
	local perception = session.context.perception
	return perception:GetTarget() ~= nil or perception:GetInvestigationCue() ~= nil
end

function Session.HasOnFootThreat(session: any): boolean
	return session.context.perception:GetTargetPlayer() ~= nil
end

function Session.GetExitCFrame(session: any): CFrame
	return session.simulationPart.CFrame * session.exitOffset
end

function Session.GetPursuitEgressCFrame(session: any): CFrame
	local exitCFrame = Session.GetExitCFrame(session)
	local offset = session.stagePoint.Position - exitCFrame.Position
	local direction = Vector3.new(offset.X, 0, offset.Z)
	if direction.Magnitude <= 0.1 then
		local lookVector = exitCFrame.LookVector
		direction = Vector3.new(lookVector.X, 0, lookVector.Z)
	end

	if direction.Magnitude <= 0.1 then
		return exitCFrame
	end

	direction = direction.Unit
	local distance = math.min(6, Vector3.new(offset.X, 0, offset.Z).Magnitude)
	if distance <= 0.1 then
		distance = 4
	end

	local position = exitCFrame.Position + direction * distance
	return CFrame.lookAt(position, position + direction)
end

function Session.TweenGarage(session: any, open: boolean)
	destroyTween(session.garageTween)
	local garageTween = TweenService:Create(
		session.garageHinge,
		GARAGE_TWEEN_INFO,
		{CFrame = open and GARAGE_OPEN_CFRAME or session.garageClosedCFrame}
	)
	session.garageTween = garageTween
	garageTween:Play()
end

function Session.EnsureGarageOpen(session: any)
	destroyTween(session.garageTween)
	session.garageTween = nil
	session.garageHinge.CFrame = GARAGE_OPEN_CFRAME
end

function Session.RestoreOnFootState(session: any)
	local context = session.context
	context.navigation:Cancel()
	context.rootPart.Anchored = false
	context.rootPart.AssemblyLinearVelocity = Vector3.zero
	context.rootPart.AssemblyAngularVelocity = Vector3.zero
	context.humanoid.AutoRotate = true
	context.humanoid.WalkSpeed = Config.RoamWalkSpeed
	context.presentation:SetCarAnimationLocked(false)
	context.presentation:SetEmotion("normal")
	context.perception:SetVisionExclusions({})
	Session.SetServerOwner(context.rootPart)
end

function Session.SetPhase(session: any, phase: string)
	session.context.rig:SetAttribute("CarPhase", phase)
	Replication.SetEvent("CAR", phase)
end

function Session.StopEngine()
	Replication.Cue("car/running", nil, false)
	Replication.Cue("car/running2", nil, false)
end

-- Restores the event resources on success, cancellation, and errors.
function Session.Cleanup(session: any)
	local context = session.context
	session.running = false
	destroyTween(session.driveTween)
	session.driveTween = nil
	Session.StopEngine()
	destroyTween(session.garageTween)
	session.garageTween = nil
	if session.carWeld then
		session.carWeld:Destroy()
		session.carWeld = nil
	end
	session.carPart.CFrame = session.carInitialCFrame
	session.simulationPart.CFrame = session.simulationInitialCFrame
	session.garageHinge.CFrame = session.garageClosedCFrame
	context.mainRemote:FireAllClients("CarDriveEnd", {Part = session.carPart})
	context.perception:SetVisionExclusions({})
	context.rootPart.Anchored = false
	context.humanoid.AutoRotate = true
	context.humanoid.WalkSpeed = Config.RoamWalkSpeed
	context.presentation:SetCarAnimationLocked(false)
	context.presentation:StopCurrent(0)
	context.rootPart.AssemblyLinearVelocity = Vector3.zero
	context.rootPart.AssemblyAngularVelocity = Vector3.zero
	context.rig:SetAttribute("CarPhase", nil)
	Replication.SetEvent(nil, nil)
	Session.SetServerOwner(context.rootPart)
	Session.SetServerOwner(session.simulationPart)
end

return Session
