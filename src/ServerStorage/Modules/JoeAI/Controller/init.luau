--!optimize 2

-- // Roblox Services

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

-- // Imports

local ActivityPlanner = require(script.Parent.ActivityPlanner)
local Awareness = require(script.Parent.Awareness)
local Config = require(script.Parent.Config)
local Diagnostics = require(script.Parent.Diagnostics)
local DoorController = require(script.Parent.DoorController)
local Navigation = require(script.Parent.Navigation)
local Perception = require(script.Parent.Perception)
local PlayerRegistry = require(script.Parent.PlayerRegistry)
local Presentation = require(script.Parent.Presentation)
local Replication = require(script.Parent.Replication)
local RouteNetwork = require(script.Parent.RouteNetwork)
local Strategy = require(script.Parent.Strategy)
local Types = require(script.Parent.Types)
local General = require(ServerStorage.Modules.General)
local Rig = require(script.Rig)
local States = require(script.States)

-- // Types

type Difficulty = Types.Difficulty

-- // Constants

local VALID_STATES: {[string]: boolean} = table.freeze({
	idle = true,
	roaming = true,
	investigating = true,
	shocked = true,
	chasing = true,
	jumpscare = true,
	tvEvent = true,
	carEvent = true,
	dormant = true,
	activity = true,
	stunned = true,
}) :: {[string]: boolean}

-- States a stun or a trip may interrupt. Anything else is mid-event, mid-grab or asleep.
local INTERRUPTIBLE_STATES: {[string]: boolean} = table.freeze({
	idle = true,
	roaming = true,
	investigating = true,
	shocked = true,
	chasing = true,
	activity = true,
	tvEvent = true,
}) :: {[string]: boolean}

local DETECTION_BLOCKED_STATES: {[string]: boolean} = table.freeze({
	dormant = true,
	shocked = true,
	chasing = true,
	jumpscare = true,
	carEvent = true,
	stunned = true,
}) :: {[string]: boolean}

-- // Main

local Controller = {}
Controller.__index = Controller

Controller.HandleIdle = States.HandleIdle
Controller.HandleRoaming = States.HandleRoaming
Controller.HandleInvestigating = States.HandleInvestigating
Controller.HandleShocked = States.HandleShocked
Controller.HandleChasing = States.HandleChasing
Controller.HandleJumpscare = States.HandleJumpscare
Controller.HandleDormant = States.HandleDormant
Controller.HandleTVEvent = States.HandleTVEvent
Controller.HandleActivity = States.HandleActivity
Controller.HandleStunned = States.HandleStunned
Controller.HandleCarEvent = States.HandleCarEvent

-- // Local Methods

local function configureDiagnostics(): boolean
	local forceInitialCarEvent = Config.ForceInitialCarEvent
	if not RunService:IsStudio() then
		Diagnostics.SetEnabled(Config.DebugStrategy)
		Diagnostics.SetSeed(nil)
		return forceInitialCarEvent
	end

	local configScript = script.Parent.Config
	local testOverridesEnabled = configScript:GetAttribute("StudioTestOverridesEnabled") == true
	Diagnostics.SetEnabled(
		testOverridesEnabled and configScript:GetAttribute("StudioDiagnosticsEnabled") == true
	)
	local testSeed = testOverridesEnabled and configScript:GetAttribute("StudioTestSeed") or nil
	Diagnostics.SetSeed(type(testSeed) == "number" and testSeed ~= 0 and testSeed or nil)
	if testOverridesEnabled then
		local studioForceInitialCar = configScript:GetAttribute("StudioForceInitialCarEvent")
		if type(studioForceInitialCar) == "boolean" then
			forceInitialCarEvent = studioForceInitialCar
		end
	end
	return forceInitialCarEvent
end

-- // Public Methods

function Controller.new(joeModel: Model, aiAssets: Script, difficulty: Difficulty): any
	local profile = Config.Difficulties[difficulty]
	assert(profile, "Invalid Joe difficulty: " .. tostring(difficulty))

	local humanoid = joeModel:FindFirstChildOfClass("Humanoid")
	local rootPart = joeModel:FindFirstChild("HumanoidRootPart")
	local mainRemote = ReplicatedStorage:FindFirstChild("main")
	assert(humanoid, "Joe Humanoid missing")
	assert(rootPart and rootPart:IsA("BasePart"), "Joe HumanoidRootPart missing")
	assert(mainRemote and mainRemote:IsA("RemoteEvent"), "ReplicatedStorage.main missing")

	local forceInitialCarEvent = configureDiagnostics()

	local registry = PlayerRegistry.new()
	local navigation = Navigation.new(humanoid, rootPart)
	local presentation = Presentation.new(joeModel)
	local perception = Perception.new(joeModel, rootPart, registry, profile)
	local doors = Workspace.House.Doors
	assert(doors:IsA("Folder"), "Joe door folder missing")
	local doorController = DoorController.new(rootPart, doors, General)
	local routeNetwork = RouteNetwork.new()
	local strategy = Strategy.new(registry, profile, routeNetwork)
	local activityPlanner = ActivityPlanner.new(rootPart, navigation, strategy, profile, routeNetwork)

	local self = setmetatable({
		rig = joeModel,
		aiAssets = aiAssets,
		humanoid = humanoid,
		rootPart = rootPart,
		mainRemote = mainRemote,
		registry = registry,
		navigation = navigation,
		presentation = presentation,
		perception = perception,
		doorController = doorController,
		strategy = strategy,
		activityPlanner = activityPlanner,
		routeNetwork = routeNetwork,
		difficulty = difficulty,
		profile = profile,
		state = "idle",
		generation = 0,
		running = false,
		started = false,
		destroyed = false,
		heartbeatDelta = 1 / 60,
		heartbeatConnection = nil,
		noiseConnection = nil,
		currentActivity = nil,
		activitySpot = nil,
		initialCarPending = forceInitialCarEvent,
		caughtTarget = nil,
		caughtHandler = nil,
		pendingSpawn = nil,
		wakeRequested = false,
		lastLostPlayer = nil,
		lastLostAt = -math.huge,
		stunSeconds = 0,
		tripAwaySeconds = nil,
	}, Controller)

	self.context = {
		rig = joeModel,
		humanoid = humanoid,
		rootPart = rootPart,
		mainRemote = mainRemote,
		navigation = navigation,
		presentation = presentation,
		perception = perception,
		strategy = strategy,
		routeNetwork = routeNetwork,
		difficulty = difficulty,
		profile = profile,
		blackboard = {},
		serverLagging = function()
			return self:ServerLagging()
		end,
		onCaught = function(player: Player): boolean
			local handler = self.caughtHandler
			if not handler then
				return true
			end
			return handler(player) ~= false
		end,
	}

	return self
end

function Controller.SetTargetFilter(self: any, filter: ((Player) -> boolean)?)
	self.registry:SetFilter(filter)
end

function Controller.SetCaughtHandler(self: any, handler: ((Player) -> boolean?)?)
	self.caughtHandler = handler
end

function Controller.Sleep(self: any)
	if self.destroyed then
		return
	end
	self.wakeRequested = false
	if self.state ~= "dormant" then
		self:SetState("dormant", "sleep")
	end
end

-- Always passes through dormant, so a wake mid-chase still drops the target and resets Joe.
function Controller.Wake(self: any, spawnPart: BasePart?)
	if self.destroyed then
		return
	end
	self.pendingSpawn = spawnPart
	self.wakeRequested = true
	if self.state ~= "dormant" then
		self:SetState("dormant", "wake")
	end
end

function Controller.CanBeStunned(self: any): boolean
	return not self.destroyed and INTERRUPTIBLE_STATES[self.state] == true
end

function Controller.Stun(self: any, seconds: number): boolean
	if not self:CanBeStunned() then
		return false
	end
	self.stunSeconds = seconds
	self:SetState("stunned", "stun")
	return true
end

-- Moves Joe between parts of the map a path cannot join, such as down the basement hatch. `floor`
-- is the point he stands on; any calm or hunting state drops to idle so he re-plans from there.
function Controller.Relocate(self: any, floor: Vector3): boolean
	if not self:CanBeStunned() then
		return false
	end
	self.navigation:Cancel()
	local standHeight = self.humanoid.HipHeight + self.rootPart.Size.Y * 0.5
	local rootCFrame = CFrame.new(floor + Vector3.new(0, standHeight, 0)) * self.rootPart.CFrame.Rotation
	self.rig:PivotTo(rootCFrame * self.rootPart.CFrame:ToObjectSpace(self.rig:GetPivot()))
	self.rootPart.AssemblyLinearVelocity = Vector3.zero
	self.humanoid:MoveTo(rootCFrame.Position)
	self:SetState("idle", "relocate")
	return true
end

-- A trip is the car event with a real wait at the far end, so it only starts from a calm state.
function Controller.StartTrip(self: any, awaySeconds: number): boolean
	if self.destroyed or (self.state ~= "roaming" and self.state ~= "idle" and self.state ~= "activity") then
		return false
	end
	self.tripAwaySeconds = awaySeconds
	self:SetState("carEvent", "trip")
	return true
end

function Controller.ServerLagging(self: any): boolean
	return self.heartbeatDelta > 0.12
end

function Controller.IsActive(self: any, state: string, generation: number): boolean
	return self.running and self.state == state and self.generation == generation
end

function Controller.WaitActive(self: any, state: string, generation: number, duration: number): boolean
	local deadline = os.clock() + duration
	while os.clock() < deadline do
		if not self:IsActive(state, generation) then
			return false
		end
		task.wait(math.min(0.05, math.max(deadline - os.clock(), 0)))
	end
	return self:IsActive(state, generation)
end

function Controller.SetState(self: any, state: string, reason: string?)
	assert(VALID_STATES[state], "Invalid Joe state: " .. state)
	if self.state == state then
		return
	end

	local previous = self.state
	self.generation += 1
	self.navigation:Cancel()
	if previous == "idle" then
		self.presentation:GetSound("thinking"):Stop()
		Replication.Cue("thinking", nil, false)
	end
	if previous == "roaming" then
		self.currentActivity = nil
		self.activityPlanner:Interrupt()
	end
	self.state = state
	self.rig:SetAttribute("AIState", state)
	Replication.SetState(state)
	Diagnostics.Record("stateTransition", {
		from = previous,
		to = state,
		reason = reason or "stateLoop",
		generation = self.generation,
	})
end

function Controller.RunStateLoop(self: any)
	local handlers: {[string]: (self: any, generation: number) -> string?} = {
		idle = Controller.HandleIdle,
		roaming = Controller.HandleRoaming,
		investigating = Controller.HandleInvestigating,
		shocked = Controller.HandleShocked,
		chasing = Controller.HandleChasing,
		jumpscare = Controller.HandleJumpscare,
		dormant = Controller.HandleDormant,
		activity = Controller.HandleActivity,
		tvEvent = Controller.HandleTVEvent,
		carEvent = Controller.HandleCarEvent,
		stunned = Controller.HandleStunned,
	} :: {[string]: (self: any, generation: number) -> string?}

	while self.running do
		local state = self.state
		local generation = self.generation
		local handler = handlers[state]
		assert(handler, "Missing Joe handler: " .. state)
		local succeeded, nextState = xpcall(function()
			return handler(self, generation)
		end, debug.traceback)

		if not succeeded then
			warn("[JoeAI] State failed: " .. tostring(nextState))
			if self.running and self.generation == generation then
				self:SetState("idle")
			end
		elseif self.running and self.generation == generation then
			self:SetState(nextState or "idle")
		end

		task.wait()
	end
end

function Controller._UpdateSenses(self: any, deltaTime: number)
	local intent = self.strategy:Update(deltaTime, self.rootPart.Position)
	if self.state == "roaming"
		and self.currentActivity
		and self.currentActivity.cancelOnGroupChange ~= false
		and (not intent or self.currentActivity.groupId ~= intent.groupId)
	then
		self:SetState("idle", "groupChanged")
	elseif self.state == "roaming"
		and self.currentActivity
		and self.currentActivity.phase == "ambient"
		and self.currentActivity.destinationSource == "authoredNode"
		and intent
		and self.activityPlanner:ShouldPrioritizeUpperFloor(intent)
	then
		self:SetState("idle", "upperFloorPriority")
	end

	local target, visualCue = self.perception:Update(deltaTime)
	if target then
		self.strategy:RecordSeen(target.player)
	end
	if visualCue then
		self.strategy:RecordSeen(visualCue.player)
		Diagnostics.Record("contactAccepted", {
			kind = "visual",
			userId = visualCue.player.UserId,
			position = visualCue.position,
		})
	end
	self.presentation:Update(deltaTime, self.state)
	self.doorController:Update(deltaTime)

	if self.initialCarPending then
		self.perception:ClearCues()
	elseif target and not DETECTION_BLOCKED_STATES[self.state] then
		local reacquired = target.player == self.lastLostPlayer
			and os.clock() - self.lastLostAt < Config.ChaseReacquireGraceDuration
		self:SetState(reacquired and "chasing" or "shocked", "confirmedSight")
	elseif not target
		and (self.state == "idle" or self.state == "roaming" or self.state == "activity")
		and self.perception:GetInvestigationCue()
	then
		self:SetState("investigating", "acceptedCue")
	end
end

function Controller.Start(self: any)
	if self.started or self.destroyed then
		return
	end
	self.started = true
	self.running = true
	self.rig:SetAttribute("AIState", self.state)
	self.rig:SetAttribute("AIDifficulty", self.difficulty)
	Replication.Bind(self.rig, self.rootPart)

	Rig.SetServerOwnership(self.rig)
	local car = Workspace.House.EventSpecials.CAR.theCar
	assert(car:IsA("Model"), "Joe car model missing")
	Rig.SetServerOwnership(car)

	self.registry:Start()
	Diagnostics.Record("controllerStarted", {
		difficulty = self.difficulty,
		forcedInitialCar = self.initialCarPending,
	})
	self.noiseConnection = Awareness.Connect(function(cue)
		if self.state == "dormant" or not self.registry:IsEligible(cue.player) then
			return
		end
		if self.perception:HearNoise(cue) then
			self.strategy:RecordHeard(cue.player)
		end
	end)
	self.heartbeatConnection = RunService.Heartbeat:Connect(function(deltaTime)
		if not self.running then
			return
		end
		if self.humanoid.Health <= 0 or not self.rig:IsDescendantOf(Workspace) or not self.rootPart.Parent then
			self:Destroy()
			return
		end
		self.heartbeatDelta = deltaTime
		Replication.Tick(deltaTime)
		if self.state == "dormant" then
			self.presentation:Update(deltaTime, self.state)
			self.doorController:Update(deltaTime)
			return
		end
		self:_UpdateSenses(deltaTime)
	end)

	task.spawn(function()
		self:RunStateLoop()
	end)
end

function Controller.Destroy(self: any)
	if self.destroyed then
		return
	end

	self.destroyed = true
	self.running = false
	self.started = false
	self.generation += 1

	if self.heartbeatConnection then
		self.heartbeatConnection:Disconnect()
		self.heartbeatConnection = nil
	end
	if self.noiseConnection then
		self.noiseConnection:Disconnect()
		self.noiseConnection = nil
	end
	if self.state == "tvEvent" or self.state == "carEvent" or self.state == "activity" then
		Rig.RestoreAfterEvent(self)
	end

	Diagnostics.Record("controllerDestroyed", {
		state = self.state,
		generation = self.generation,
	})
	self.navigation:Destroy()
	self.doorController:Destroy()
	self.activityPlanner:Destroy()
	self.strategy:Destroy()
	self.routeNetwork:Destroy()
	self.perception:Destroy()
	self.presentation:Destroy()
	self.registry:Destroy()
	Replication.Unbind(self.rig)
	self.rootPart.Anchored = false
	self.humanoid.AutoRotate = true
end

return Controller
