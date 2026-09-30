--!strict
--!optimize 2

-- // Roblox Services

local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

-- // Imports

local Config = require(script.Parent.Parent.Config)
local Replication = require(script.Parent.Parent.Replication)

-- // Types

export type Kind = "Seated" | "Inspect" | "LookAround" | "Stand"

-- // Constants

local SPOT_TAG = "JoeActivity"
local EVENT_TYPE = "ACTIVITY"
local STEP = 0.1
local SEAT_ENTER_TRACK = "SofaSitStart"
local SEAT_LOOP_TRACK = "SofaSitIdle"

-- The Activity attribute values from docs/WORLD.md, mapped onto the four behaviours Joe has.
local KINDS: {[string]: Kind} = table.freeze({
	Sit = "Seated",
	Sleep = "Seated",
	Watch = "Seated",
	Use = "Inspect",
	Cook = "Inspect",
	Inspect = "Inspect",
	Patrol = "LookAround",
	LookAround = "LookAround",
	Idle = "Stand",
}) :: any

local DEFAULT_LOOP_TRACKS: {[Kind]: string} = table.freeze({
	Seated = SEAT_LOOP_TRACK,
	Inspect = "Inspect",
	LookAround = "LookAround",
	Stand = "Idle",
}) :: any

-- // Main

local ActivitySpot = {}

-- // Local Methods

local function numberAttribute(spot: BasePart, name: string, fallback: number): number
	local value = spot:GetAttribute(name)
	if type(value) == "number" and value == value and value >= 0 and value < math.huge then
		return value
	end
	return fallback
end

local function flatFacing(position: Vector3, direction: Vector3): CFrame?
	local flat = Vector3.new(direction.X, 0, direction.Z)
	if flat.Magnitude < 0.1 then
		return nil
	end
	return CFrame.lookAt(position, position + flat)
end

local function turnTo(context: any, direction: Vector3, seconds: number)
	local target = flatFacing(context.rootPart.Position, direction)
	if not target then
		return
	end
	TweenService:Create(
		context.rootPart,
		TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
		{CFrame = target}
	):Play()
end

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

-- Returns false only when interrupted; abandoning early still counts as a finished activity.
local function dwell(duration: number, isActive: () -> boolean, onStep: ((elapsed: number) -> ())?): boolean
	local elapsed = 0
	while elapsed < duration do
		if not isActive() then
			return false
		end
		if math.random() < Config.ActivityAbandonChancePerSecond * STEP then
			return true
		end
		task.wait(STEP)
		elapsed += STEP
		if onStep then
			onStep(elapsed)
		end
	end
	return isActive()
end

local function loopTrackFor(spot: BasePart, kind: Kind): string
	local custom = spot:GetAttribute("AnimName")
	if type(custom) == "string" and custom ~= "" then
		return custom
	end
	return DEFAULT_LOOP_TRACKS[kind]
end

local function stopInPlace(context: any)
	context.navigation:Cancel()
	context.humanoid:MoveTo(context.rootPart.Position)
	context.humanoid.WalkSpeed = 0
	context.humanoid.AutoRotate = false
end

local function runSeated(context: any, spot: BasePart, duration: number, isActive: () -> boolean): boolean
	local standCFrame = context.rig:GetPivot()
	local data = {enter = SEAT_ENTER_TRACK, loop = loopTrackFor(spot, "Seated")}

	stopInPlace(context)
	if spot:GetAttribute("Activity") == "Sleep" then
		context.presentation:SetEmotion("tired")
	end
	context.rootPart.Anchored = true
	context.rig:PivotTo(spot.CFrame)
	Replication.SetEvent(EVENT_TYPE, "entering", 1.5, data)
	local enter = context.presentation:Play(SEAT_ENTER_TRACK)
	local seated = waitWhileActive((enter.Length > 0 and enter.Length or 1) + 0.3, isActive)

	if seated then
		Replication.SetEvent(EVENT_TYPE, "active", nil, data)
		context.presentation:Play(SEAT_LOOP_TRACK)
		seated = dwell(duration, isActive)
	end

	if seated then
		Replication.SetEvent(EVENT_TYPE, "exiting", 1.5, data)
		local exitTrack = context.presentation:GetTrack(SEAT_ENTER_TRACK)
		context.presentation:StopCurrent(0.15)
		exitTrack:Play(0.15)
		exitTrack.TimePosition = exitTrack.Length
		exitTrack:AdjustSpeed(-1)
		waitWhileActive((exitTrack.Length > 0 and exitTrack.Length or 1) + 0.3, isActive)
		exitTrack:AdjustSpeed(1)
	end

	-- Unanchoring inside the seat geometry would wedge Joe in the furniture, so he always
	-- stands back up where he approached from, even when a sighting cut the sit short.
	context.rig:PivotTo(standCFrame)
	context.rootPart.Anchored = false
	return seated and isActive()
end

local function runStanding(
	context: any,
	spot: BasePart,
	kind: Kind,
	duration: number,
	isActive: () -> boolean
): boolean
	stopInPlace(context)
	local facing = spot.CFrame.LookVector
	turnTo(context, facing, 0.4)
	Replication.SetEvent(EVENT_TYPE, "active", nil, {loop = loopTrackFor(spot, kind)})
	context.presentation:Play("Idle")
	if kind == "Inspect" then
		Replication.Cue("thinking")
	end

	local nextGlanceAt = Config.ActivityLookAroundInterval
	local glanceSide = if math.random() < 0.5 then 1 else -1
	local onStep = if kind == "LookAround"
		then function(elapsed: number)
			if elapsed < nextGlanceAt then
				return
			end
			nextGlanceAt = elapsed + Config.ActivityLookAroundInterval * (0.75 + math.random() * 0.5)
			glanceSide = -glanceSide
			local angle = math.rad(Config.ActivityLookAroundAngle * (0.5 + math.random() * 0.5)) * glanceSide
			turnTo(context, CFrame.fromAxisAngle(Vector3.yAxis, angle):VectorToWorldSpace(facing), 0.6)
		end
		else nil

	return dwell(duration, isActive, onStep)
end

-- // Public Methods

function ActivitySpot.GetSpots(): {BasePart}
	local spots: {BasePart} = {}
	for _, instance in CollectionService:GetTagged(SPOT_TAG) do
		if instance:IsA("BasePart") and instance:IsDescendantOf(Workspace) then
			table.insert(spots, instance)
		end
	end
	return spots
end

function ActivitySpot.KindOf(spot: BasePart): Kind
	local kind = spot:GetAttribute("Activity")
	return if type(kind) == "string" and KINDS[kind] then KINDS[kind] else "Stand"
end

function ActivitySpot.Weight(spot: BasePart): number
	return numberAttribute(spot, "DwellWeight", 1)
end

-- A seat's part sits inside the furniture, so Joe walks to a point in front of it instead.
function ActivitySpot.ApproachPosition(spot: BasePart): Vector3
	if ActivitySpot.KindOf(spot) == "Seated" then
		return (spot.CFrame * CFrame.new(0, 0, -Config.ActivitySeatApproachDistance)).Position
	end
	return spot.Position
end

function ActivitySpot.Run(context: any, spot: BasePart, isActive: () -> boolean): boolean
	if not isActive() or not spot:IsDescendantOf(Workspace) then
		return false
	end
	local kind = ActivitySpot.KindOf(spot)
	local defaults = (Config.ActivityDurations :: any)[kind]
	local minimum = numberAttribute(spot, "MinDwellSeconds", defaults.Minimum)
	local maximum = math.max(minimum, numberAttribute(spot, "MaxDwellSeconds", defaults.Maximum))
	local duration = minimum + math.random() * (maximum - minimum)

	local succeeded, completed = xpcall(function()
		if kind == "Seated" then
			return runSeated(context, spot, duration, isActive)
		end
		return runStanding(context, spot, kind :: Kind, duration, isActive)
	end, debug.traceback)
	Replication.SetEvent(nil, nil)
	context.presentation:SetEmotion("normal")
	if not succeeded then
		error(completed, 0)
	end
	return completed
end

return ActivitySpot
