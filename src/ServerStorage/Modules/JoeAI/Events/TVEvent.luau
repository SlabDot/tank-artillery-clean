--!strict
--!optimize 2

-- // Roblox Services

-- // Imports

local Config = require(script.Parent.Parent.Config)
local Replication = require(script.Parent.Parent.Replication)
local Television = require(script.Parent.Parent.Parent.Television)

-- // Main

local TVEvent = {}

-- // Local Methods

local function waitWhileActive(duration: number, isActive: () -> boolean): boolean
	local deadline = os.clock() + duration
	while os.clock() < deadline do
		if not isActive() then
			return false
		end
		task.wait(math.min(0.05, math.max(deadline - os.clock(), 0)))
	end
	return isActive()
end

local function setTelevisionEnabled(screen: BasePart, enabled: boolean)
	Television.SetEnabled(screen, enabled)
end

-- // Public Methods

local function run(context: any, isActive: () -> boolean): boolean
	local television = workspace.House.EventSpecials.TV
	assert(television:IsA("Folder"), "Joe TV event folder missing")
	local sitPoint = television.sit_point
	local exitPoint = television.exit_point
	local screen = Television.GetScreen()
	assert(sitPoint:IsA("BasePart"), "TV sit point missing")
	assert(exitPoint:IsA("BasePart"), "TV exit point missing")
	assert(screen, "TV screen missing")

	context.navigation:Cancel()
	context.humanoid:MoveTo(context.rootPart.Position)
	context.humanoid.WalkSpeed = 0
	context.humanoid.AutoRotate = false
	context.rootPart.Anchored = true
	context.rig:PivotTo(sitPoint.CFrame * CFrame.Angles(0, math.pi, 0))
	Replication.SetEvent("TV", "entering", 1.5)

	local sitStart = context.presentation:Play("SofaSitStart")
	if not waitWhileActive((sitStart.Length > 0 and sitStart.Length or 1) + 0.5, isActive) then
		setTelevisionEnabled(screen, false)
		context.rootPart.Anchored = false
		context.humanoid.AutoRotate = true
		context.humanoid.WalkSpeed = Config.RoamWalkSpeed
		Replication.SetEvent(nil, nil)
		return false
	end

	setTelevisionEnabled(screen, true)
	Replication.SetEvent("TV", "watching")
	context.presentation:Play("SofaSitIdle")

	local reactions = {
		{track = "SofaLaugh1", sound = "laugh1"},
		{track = "SofaLaugh2", sound = "laugh2"},
		{track = "SofaAngry", sound = "angry"},
	}
	local duration = math.random(15, 20)
	local elapsed = 0
	local reactionElapsed = 0

	while elapsed < duration and isActive() and screen:GetAttribute("InteractionPowered") == true do
		task.wait(0.1)
		elapsed += 0.1
		reactionElapsed += 0.1

		if reactionElapsed >= 5 then
			reactionElapsed = 0
			local reaction = reactions[math.random(1, #reactions)]
			local track = context.presentation:Play(reaction.track)
			context.presentation:GetTVSound(reaction.sound):Play()
			local cueName = if reaction.sound == "laugh1" then "tvLaugh1"
				elseif reaction.sound == "laugh2" then "tvLaugh2"
				else "tvAngry"
			Replication.Cue(cueName)
			if not waitWhileActive((track.Length > 0 and track.Length or 1) + 0.5, isActive) then
				break
			end
			context.presentation:Play("SofaSitIdle")
		end
	end

	setTelevisionEnabled(screen, false)
	Replication.SetEvent("TV", "exiting", 1.5)
	if not isActive() then
		context.rootPart.Anchored = false
		context.humanoid.AutoRotate = true
		context.humanoid.WalkSpeed = Config.RoamWalkSpeed
		Replication.SetEvent(nil, nil)
		return false
	end

	local exitTrack = context.presentation:GetTrack("SofaSitStart")
	context.presentation:StopCurrent(0.15)
	exitTrack:Play(0.15)
	exitTrack.TimePosition = exitTrack.Length
	exitTrack:AdjustSpeed(-1)
	waitWhileActive((exitTrack.Length > 0 and exitTrack.Length or 1) + 0.5, isActive)
	exitTrack:AdjustSpeed(1)

	context.rootPart.Anchored = false
	context.humanoid.WalkSpeed = Config.RoamWalkSpeed
	context.rig:PivotTo(exitPoint.CFrame * CFrame.Angles(0, math.pi, 0))
	context.humanoid.AutoRotate = true
	Replication.SetEvent(nil, nil)
	return isActive()
end

function TVEvent.Run(context: any, isActive: () -> boolean): boolean
	if not isActive() or not Television.GetScreen() then return false end
	local succeeded, completed = xpcall(function()
		return run(context, isActive)
	end, debug.traceback)
	local screen = Television.GetScreen()
	if screen then setTelevisionEnabled(screen, false) end
	Replication.SetEvent(nil, nil)
	if not succeeded then error(completed, 0) end
	return completed
end

return TVEvent
