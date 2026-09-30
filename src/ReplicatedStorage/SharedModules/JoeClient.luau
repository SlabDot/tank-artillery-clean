--!optimize 2

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local SharedModules = ReplicatedStorage:WaitForChild("SharedModules")
local CarCurve = require(SharedModules:WaitForChild("JoeCarCurve"))
local JoeAssets = require(SharedModules:WaitForChild("JoeAssets"))
local JoeClientAnimation = require(SharedModules:WaitForChild("JoeClientAnimation"))
local JoeClientAudio = require(SharedModules:WaitForChild("JoeClientAudio"))
local JoeSnapshotBuffer = require(SharedModules:WaitForChild("JoeSnapshotBuffer"))
local JoeTelevisionView = require(SharedModules:WaitForChild("JoeTelevisionView"))
local JoeVisualRig = require(SharedModules:WaitForChild("JoeVisualRig"))

type CarTimeline = {
	startedAt: number,
	origin: CFrame,
	joeOffset: CFrame,
	segments: { any },
}

type EventState = {
	id: number,
	eventType: string,
	phase: string,
	startedAt: number,
	duration: number?,
}

local INTERPOLATION_DELAY = 0.1
local CORRECTION_SPEED = 30
local WORLD_REFRESH_INTERVAL = 0.5
local WALK_STEP_INTERVAL = 0.55
local RUN_STEP_INTERVAL = 0.385
local JUMPSCARE_OVERRIDE_PADDING = 0.5
local READY_RETRY_INTERVAL = 1
local PACKET_SILENCE_TIMEOUT = 2

local VISUAL_NAME = JoeVisualRig.VISUAL_NAME
local OWNER_ATTRIBUTE = "JoeClientOwner"
local CAR_ON_FOOT_PHASES = JoeClientAnimation.CAR_ON_FOOT_PHASES

local SILENT_STATES: { [string]: boolean } = table.freeze({
	idle = true,
	shocked = true,
	jumpscare = true,
	tvEvent = true,
})

local serverJoe = Workspace:FindFirstChild("JoeNPC")
local template = JoeAssets.VisualTemplate()
local visual: Model? = nil
local rootPart: BasePart? = nil
local renderCFrame: CFrame? = nil
local currentState = "idle"
local currentEventType: string? = nil
local currentEventPhase: string? = nil
local actionOverrideUntil = 0
local lastEventId = -1
local renderConnection: RBXScriptConnection? = nil
local visualWatchConnection: RBXScriptConnection? = nil
local activeCarTimeline: CarTimeline? = nil
local ownerToken = HttpService:GenerateGUID(false)
local serverWatchConnection: RBXScriptConnection? = nil
local networkConnection: RBXScriptConnection? = nil
local nextWorldRefresh = 0
local initialized = false
local hasBootstrap = false
local started = false
local generation = 0

local function setServerJoeHidden(hidden: boolean)
	local modifier = hidden and 1 or 0

	if not serverJoe then
		return
	end
	for _, instance in serverJoe:GetDescendants() do
		if instance:IsA("BasePart") or instance:IsA("Decal") then
			instance.LocalTransparencyModifier = modifier
		end
	end
end

local function ownsVisual(): boolean
	local currentVisual = visual

	return currentVisual ~= nil
		and currentVisual.Parent == Workspace
		and currentVisual:GetAttribute(OWNER_ATTRIBUTE) == ownerToken
end

local function resetRuntimeState()
	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end

	if visualWatchConnection then
		visualWatchConnection:Disconnect()
		visualWatchConnection = nil
	end

	if serverWatchConnection then
		serverWatchConnection:Disconnect()
		serverWatchConnection = nil
	end
	JoeClientAnimation.Reset()
	initialized = false
	hasBootstrap = false

	rootPart = nil
	renderCFrame = nil
	currentState = "idle"
	currentEventType = nil
	currentEventPhase = nil
	actionOverrideUntil = 0
	lastEventId = -1
	activeCarTimeline = nil

	JoeSnapshotBuffer.Clear()
	JoeClientAudio.Reset()
end

local function isCarOnFoot(): boolean
	return currentEventType == "CAR" and currentEventPhase ~= nil and CAR_ON_FOOT_PHASES[currentEventPhase] == true
end

local function updateStateTrack(horizontalSpeed: number)
	if Workspace:GetServerTimeNow() < actionOverrideUntil then
		return
	end
	JoeClientAnimation.UpdateForState(currentState, currentEventType, currentEventPhase, horizontalSpeed)
end

local function refreshWorld()
	local current = Workspace:FindFirstChild("JoeNPC")
	if current ~= serverJoe or not serverWatchConnection then
		if serverWatchConnection then
			serverWatchConnection:Disconnect()
			serverWatchConnection = nil
		end
		serverJoe = current
		if current then
			setServerJoeHidden(initialized and JoeSnapshotBuffer.Count() > 0)
			serverWatchConnection = current.DescendantAdded:Connect(function(child)
				if child:IsA("BasePart") or child:IsA("Decal") then
					child.LocalTransparencyModifier = (initialized and JoeSnapshotBuffer.Count() > 0) and 1 or 0
				end
			end)
		end
	end
	JoeTelevisionView.Refresh()
end

local function carTimelineFrom(eventState: EventState): CarTimeline?
	local data = (eventState :: any).data
	if
		type(data) ~= "table"
		or typeof(data.Origin) ~= "CFrame"
		or typeof(data.JoeOffset) ~= "CFrame"
		or type(data.Segments) ~= "table"
	then
		return nil
	end
	return {
		startedAt = eventState.startedAt,
		origin = data.Origin,
		joeOffset = data.JoeOffset,
		segments = data.Segments,
	}
end

local function clearEvent()
	activeCarTimeline = nil
	currentEventType = nil
	currentEventPhase = nil
	JoeTelevisionView.SetEnabled(false)
end

local function handleEvent(eventState: EventState?)
	if not eventState then
		clearEvent()
		lastEventId = math.max(lastEventId, 0)
		return
	end
	if eventState.id < lastEventId then
		return
	end
	lastEventId = eventState.id
	currentEventType = eventState.eventType
	currentEventPhase = eventState.phase

	local eventType, phase = eventState.eventType, eventState.phase
	if eventType == "TV" then
		if phase ~= "entering" then
			JoeTelevisionView.SetEnabled(phase == "watching")
		end
	elseif eventType == "ACTIVITY" then
		activeCarTimeline = nil
	elseif eventType == "CAR" then
		JoeTelevisionView.SetEnabled(false)
		if phase == "driving" then
			-- A malformed driving payload keeps the timeline already in flight.
			activeCarTimeline = carTimelineFrom(eventState) or activeCarTimeline
		else
			activeCarTimeline = nil
		end
	else
		clearEvent()
		return
	end
	JoeClientAnimation.OnEvent(eventType, phase, (eventState :: any).data)
end

local function getRenderTarget(): (CFrame?, Vector3)
	local carTimeline = activeCarTimeline
	if carTimeline then
		local elapsed = Workspace:GetServerTimeNow() - carTimeline.startedAt - INTERPOLATION_DELAY
		local carCFrame = CarCurve.Evaluate(carTimeline.origin, carTimeline.segments, elapsed)
		return carCFrame * carTimeline.joeOffset, Vector3.zero
	end
	return JoeSnapshotBuffer.Sample(Workspace:GetServerTimeNow() - INTERPOLATION_DELAY)
end

local function footstepInterval(horizontalSpeed: number): number?
	if
		horizontalSpeed < 1
		or SILENT_STATES[currentState]
		or (currentState == "carEvent" and not isCarOnFoot())
	then
		return nil
	end
	local running = currentState == "chasing" or currentEventPhase == "pursuing"
	return if running then RUN_STEP_INTERVAL else WALK_STEP_INTERVAL
end

local function render(deltaTime: number)
	if not ownsVisual() then
		if renderConnection then
			renderConnection:Disconnect()
			renderConnection = nil
		end
		return
	end

	if os.clock() >= nextWorldRefresh then
		nextWorldRefresh = os.clock() + WORLD_REFRESH_INTERVAL
		refreshWorld()
	end
	local targetCFrame, velocity = getRenderTarget()
	if not targetCFrame then
		return
	end

	if not renderCFrame then
		renderCFrame = targetCFrame
	else
		local alpha = 1 - math.exp(-CORRECTION_SPEED * deltaTime)
		renderCFrame = renderCFrame:Lerp(targetCFrame, alpha)
	end

	local currentVisual = visual
	if currentVisual then
		currentVisual:PivotTo(renderCFrame)
	end

	local horizontalSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	updateStateTrack(horizontalSpeed)
	JoeClientAudio.StepFootsteps(deltaTime, footstepInterval(horizontalSpeed), rootPart, visual, serverJoe)
end

local JoeClient = {}

function JoeClient.Init()
	if initialized and ownsVisual() then
		return
	end

	resetRuntimeState()

	local clone = JoeVisualRig.SelectExisting(serverJoe)
	if not clone then
		clone = template:Clone()
		clone.Name = VISUAL_NAME
		clone.Parent = Workspace
	end

	clone:SetAttribute(OWNER_ATTRIBUTE, ownerToken)
	visual = clone
	rootPart = clone:FindFirstChild("HumanoidRootPart")

	assert(rootPart and rootPart:IsA("BasePart"), "JoeVisual HumanoidRootPart missing")

	JoeVisualRig.Prepare(clone)
	local heads = JoeClientAnimation.Load(clone)
	JoeClientAudio.Load(rootPart)
	JoeClientAnimation.BindHeads(heads)
	JoeClientAnimation.Play("Idle", 0)

	visualWatchConnection = Workspace.ChildAdded:Connect(function(child)
		if child == visual or child.Name ~= VISUAL_NAME or not child:IsA("Model") then
			return
		end

		task.defer(function()
			if ownsVisual() and child.Parent == Workspace and child ~= visual then
				child:Destroy()
			end
		end)
	end)

	initialized = true
	refreshWorld()
	renderConnection = RunService.PreRender:Connect(render)
end

function JoeClient.HandleRemote(action: string, data: any): boolean
	if type(action) ~= "string" then
		return false
	end
	if string.sub(action, 1, 4) == "joe/" and (not initialized or not ownsVisual()) then
		return true
	end

	if action == "joe/bootstrap" then
		if not JoeSnapshotBuffer.IsPayload(data) then
			return true
		end
		currentState = type(data.state) == "string" and data.state or currentState
		JoeClientAnimation.SetEmotion(type(data.emotion) == "string" and data.emotion or "normal")
		JoeSnapshotBuffer.Restart(data)
		renderCFrame = data.cframe
		local currentVisual = visual
		if currentVisual then
			currentVisual:PivotTo(data.cframe)
		end
		hasBootstrap = true
		setServerJoeHidden(true)
		handleEvent(data.event)
		return true
	elseif action == "joe/snapshot" then
		if JoeSnapshotBuffer.IsPayload(data) then
			JoeSnapshotBuffer.Add(data)
		end
		return true
	elseif action == "joe/state" then
		if type(data) == "table" then
			if type(data.state) == "string" then
				currentState = data.state
			end
			if type(data.emotion) == "string" then
				JoeClientAnimation.SetEmotion(data.emotion)
			end
		end
		return true
	elseif action == "joe/cue" then
		if type(data) == "table" then
			JoeClientAudio.PlayCue(data)
		end
		return true
	elseif action == "joe/event" then
		handleEvent(type(data) == "table" and data or nil)
		return true
	elseif action == "joe/jumpscare" then
		activeCarTimeline = nil
		actionOverrideUntil = Workspace:GetServerTimeNow()
			+ JoeClientAnimation.PlayJumpscare()
			+ JUMPSCARE_OVERRIDE_PADDING
		return false
	end
	return false
end

-- Networking starts independently of streamed map objects and interface setup.
function JoeClient.Start()
	if started then
		return
	end
	started = true
	generation += 1
	local session = generation
	local remote = ReplicatedStorage:WaitForChild("main") :: RemoteEvent
	networkConnection = remote.OnClientEvent:Connect(function(action, data)
		JoeClient.HandleRemote(action, data)
	end)
	task.spawn(function()
		local warned = false
		while started and generation == session do
			if not initialized or not ownsVisual() then
				local ok, message = pcall(JoeClient.Init)
				if not ok then
					resetRuntimeState()
					setServerJoeHidden(false)
					if not warned then
						warn("Joe client initialization: " .. tostring(message))
						warned = true
					end
				end
			end
			local silent = JoeSnapshotBuffer.SecondsSincePacket() > PACKET_SILENCE_TIMEOUT
			if initialized and ownsVisual() and (not hasBootstrap or silent) then
				remote:FireServer("joe/ready")
			end
			task.wait(READY_RETRY_INTERVAL)
		end
	end)
end

function JoeClient.GetVisual(): Model?
	return ownsVisual() and visual or nil
end

function JoeClient.Destroy()
	started = false
	generation += 1
	if networkConnection then
		networkConnection:Disconnect()
		networkConnection = nil
	end
	local ownedVisual = ownsVisual() and visual or nil

	resetRuntimeState()

	if ownedVisual and ownedVisual.Parent then
		ownedVisual:Destroy()
	end

	visual = nil

	if #JoeVisualRig.Candidates() == 0 then
		setServerJoeHidden(false)
	end
end

return JoeClient
