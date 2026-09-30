--!optimize 2

-- // Roblox Services

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

-- // Imports

local Config = require(script.Parent.Parent.Config)
local Diagnostics = require(script.Parent.Parent.Diagnostics)
local Jumpscare = require(script.Parent.Parent.Jumpscare)
local Pursuit = require(script.Parent.Parent.Pursuit)
local Replication = require(script.Parent.Parent.Replication)
local ActivitySpot = require(script.Parent.Parent.Events.ActivitySpot)
local CarEvent = require(script.Parent.Parent.Events.CarEvent)
local TVEvent = require(script.Parent.Parent.Events.TVEvent)
local Rig = require(script.Parent.Rig)

-- // Main

local States = {}

-- // Local Methods

local function preserveRoamingMomentum(self: any)
	local position = self.activityPlanner:GetContinuityPosition()
	if position and self.rootPart.Parent then
		-- This command bridges only the short planning window. The validated path
		-- replaces it immediately, so route selection no longer looks like a stop.
		self.humanoid:MoveTo(position)
	end
end

local function rootCFrameOnSpawn(self: any, spawnPart: BasePart): CFrame
	local standHeight = spawnPart.Size.Y * 0.5 + self.humanoid.HipHeight + self.rootPart.Size.Y * 0.5
	return spawnPart.CFrame + Vector3.new(0, standHeight, 0)
end

local function buildForcedCarChoice(self: any): any
	local carPoint = Workspace.PathfindingPoints.Event.CAR
	assert(carPoint:IsA("BasePart"), "Joe car event point missing")
	local intent = self.strategy:GetCurrentIntent()
	local choice = {
		key = "event:CAR",
		state = "carEvent",
		position = carPoint.Position,
		groupId = intent and intent.groupId or 0,
		memberUserIds = intent and intent.memberUserIds or {},
		duration = 0,
		phase = "ambient",
		appliesPressure = false,
		cancelOnGroupChange = false,
		destinationSource = "eventPoint",
	}
	Diagnostics.Record("activitySelected", {
		groupId = choice.groupId,
		phase = "ambient",
		position = choice.position,
		destinationSource = "eventPoint",
		state = "carEvent",
		forced = true,
	})
	return choice
end

local function isWaypointSafe(self: any, choice: any, waypointPosition: Vector3): boolean
	if choice.destinationSource ~= "authoredNode"
		or (choice.phase == "ambient" and choice.cancelOnGroupChange == false)
	then
		return true
	end
	local safe: boolean
	if choice.phase == "disengage" then
		safe = self.strategy:ValidateRetreat(
			choice.groupId,
			choice.position,
			nil,
			self.rootPart.Position,
			waypointPosition
		)
	else
		safe = self.strategy:ValidateStrategicProgress(
			self.rootPart.Position,
			waypointPosition,
			choice.position
		)
	end
	if not safe then
		choice.safetyCancelled = true
		return false
	end
	return true
end

-- Restores the rig on success, cancellation and errors alike, then rethrows.
local function runEvent(self: any, state: string, generation: number, run: () -> ()): boolean
	local succeeded, failure = xpcall(run, debug.traceback)
	if not self.destroyed then
		Rig.RestoreAfterEvent(self)
	end
	if not succeeded then
		error(failure, 0)
	end
	return self:IsActive(state, generation)
end

-- // Public Methods

function States.HandleIdle(self: any, generation: number): string?
	-- Idle is now a transition state, not a blocking "thinking" phase. Strategic
	-- events can still stop Joe explicitly, while normal patrol resumes immediately.
	self.presentation:GetSound("thinking"):Stop()
	Replication.Cue("thinking", nil, false)
	self.humanoid.AutoRotate = true
	self.humanoid.WalkSpeed = Config.RoamWalkSpeed
	self.presentation:SetEmotion("normal")
	self.presentation:Play("Idle")

	return self:IsActive("idle", generation) and "roaming" or nil
end

function States.HandleRoaming(self: any, generation: number): string?
	self.humanoid.AutoRotate = true
	self.humanoid.WalkSpeed = Config.RoamWalkSpeed

	local choice = self.currentActivity
	if not choice and self.initialCarPending then
		choice = buildForcedCarChoice(self)
	end
	choice = choice or self.activityPlanner:Select()
	if not self:IsActive("roaming", generation) then
		self.activityPlanner:Interrupt()
		return nil
	end
	self.currentActivity = choice
	if not choice then
		-- No artificial thinking state. Failed/cooling destinations are skipped and
		-- selection retries on the next scheduler slice without cancelling movement.
		preserveRoamingMomentum(self)
		task.wait()
		return self:IsActive("roaming", generation) and "roaming" or nil
	end

	local token = self.navigation:NewToken()
	local succeeded, result = self.navigation:FollowPath(
		choice.position,
		token,
		function()
			return self:IsActive("roaming", generation)
				and (not choice.deadline or os.clock() < choice.deadline)
		end,
		function()
			return self:ServerLagging()
		end,
		function(waypointPosition: Vector3)
			return isWaypointSafe(self, choice, waypointPosition)
		end,
		choice.preparedWaypoints
	)
	if not self:IsActive("roaming", generation) then
		return nil
	end

	self.currentActivity = nil
	if not succeeded then
		if choice.safetyCancelled then
			self.activityPlanner:AbortForSafety(choice)
			return "roaming"
		elseif result == "noPath" or result == "stuck" then
			self.activityPlanner:RecordFailure(choice, result)
		elseif result == "cancelled" and choice.deadline and os.clock() >= choice.deadline then
			self.activityPlanner:Complete(choice)
			preserveRoamingMomentum(self)
			return "roaming"
		end
		preserveRoamingMomentum(self)
		return "roaming"
	end

	self.activityPlanner:MarkUsed(choice)
	local _, startsPressure = self.activityPlanner:Complete(choice)
	if startsPressure and choice.sectorId and choice.memberUserIds then
		self.strategy:RecordPressure(choice.groupId, choice.sectorId, choice.memberUserIds)
	end
	if choice.state == "carEvent" then
		self.initialCarPending = false
	end
	if choice.state ~= "roaming" then
		self.activitySpot = choice.spot
		return choice.state
	end
	preserveRoamingMomentum(self)
	if choice.duration > 0
		and not self:WaitActive("roaming", generation, choice.duration)
	then
		return nil
	end
	-- Continue selecting the next route without bouncing through idle; SetState
	-- cancels movement on state changes, which caused a visible stop between legs.
	return "roaming"
end

function States.HandleInvestigating(self: any, generation: number): string?
	local cue = self.perception:ConsumeInvestigationCue()
	if not cue then
		return "roaming"
	end

	self.humanoid.AutoRotate = true
	self.humanoid.WalkSpeed = Config.RoamWalkSpeed
	self.presentation:SetEmotion("normal")
	local token = self.navigation:NewToken()
	self.navigation:FollowPath(
		cue.position,
		token,
		function()
			return self:IsActive("investigating", generation) and self.perception:GetTarget() == nil
		end,
		function()
			return self:ServerLagging()
		end
	)
	if not self:IsActive("investigating", generation) then
		return nil
	end
	if self.perception:GetTarget() then
		return "shocked"
	end

	local elapsed = 0
	local duration = cue.kind == "visual"
		and Config.VisionInvestigationDuration
		or math.clamp(self.profile.SearchDuration, 2, 4)
	while elapsed < duration and self:IsActive("investigating", generation) do
		if self.perception:GetTarget() then
			return "shocked"
		end
		task.wait(0.1)
		elapsed += 0.1
	end
	return self:IsActive("investigating", generation) and "roaming" or nil
end

function States.HandleShocked(self: any, generation: number): string?
	self.humanoid:MoveTo(self.rootPart.Position)
	self.humanoid.WalkSpeed = 0
	self.humanoid.AutoRotate = false
	self.presentation:SetEmotion("shocked")
	local shockedTrack = self.presentation:Play("Shocked")
	self.presentation:GetSound("gasp"):Play()
	Replication.Cue("gasp")

	local targetPosition = self.perception:GetLastSeenPosition()
	if targetPosition then
		local offset = targetPosition - self.rootPart.Position
		local flatDirection = Vector3.new(offset.X, 0, offset.Z)
		if flatDirection.Magnitude > 0.1 then
			TweenService:Create(
				self.rootPart,
				TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{CFrame = CFrame.new(self.rootPart.Position, self.rootPart.Position + flatDirection)}
			):Play()
		end
	end

	local duration = shockedTrack.Length > 0 and shockedTrack.Length or 1.5
	local runLeadTime = math.min(Config.AnimationTransitionLeadTime, duration)
	if not self:WaitActive("shocked", generation, duration - runLeadTime) then
		return nil
	end

	self.presentation:GetTrack("Run"):Play(0)
	if not self:WaitActive("shocked", generation, runLeadTime) then
		return nil
	end
	return "chasing"
end

function States.HandleChasing(self: any, generation: number): string?
	local result, target = Pursuit.Run(self.context, function()
		return self:IsActive("chasing", generation)
	end)

	if result == "caught" and target then
		local intent = self.strategy:GetIntentForPlayer(target.player)
		if intent then
			self.strategy:RecordPressure(intent.groupId, intent.sectorId, {target.player.UserId})
		end
		self.caughtTarget = target
		return "jumpscare"
	end
	if result == "investigate" then
		self.perception:ForgetTarget()
		return "investigating"
	end
	if result == "lost" or result == "unreachable" then
		local player = self.perception:GetTargetPlayer()
		local intent = player and self.strategy:GetIntentForPlayer(player) or nil
		if intent and player then
			self.strategy:RecordPressure(intent.groupId, intent.sectorId, {player.UserId})
			self.activityPlanner:RequestDisengage(intent)
		end
		if player and result == "unreachable" then
			self.registry:Ignore(player, Config.ChaseUnreachableIgnoreDuration)
		elseif player then
			self.lastLostPlayer = player
			self.lastLostAt = os.clock()
		end
		self.perception:ForgetTarget()
		return "roaming"
	end
	return nil
end

function States.HandleJumpscare(self: any, generation: number): string?
	local target = self.caughtTarget
	self.caughtTarget = nil

	if not target
		or not target.player
		or not target.character
		or target.player.Character ~= target.character
		or not target.character.Parent
	then
		self.perception:ForgetTarget()
		return self:IsActive("jumpscare", generation) and "idle" or nil
	end

	local succeeded, failure = xpcall(Jumpscare.Run, debug.traceback, self.context, target, function()
		return self:IsActive("jumpscare", generation)
	end)
	self.perception:ForgetTarget()
	if not succeeded then
		error(failure, 0)
	end
	return self:IsActive("jumpscare", generation) and "idle" or nil
end

function States.HandleDormant(self: any, generation: number): string?
	Rig.RestoreAfterEvent(self)
	self.caughtTarget = nil
	self.lastLostPlayer = nil
	self.perception:ForgetTarget()
	self.perception:ClearCues()
	self.humanoid:MoveTo(self.rootPart.Position)
	self.presentation:SetEmotion("normal")
	self.presentation:Play("Idle")

	while self:IsActive("dormant", generation) do
		local spawnPart = self.pendingSpawn
		if spawnPart then
			self.pendingSpawn = nil
			local rootCFrame = rootCFrameOnSpawn(self, spawnPart)
			self.rig:PivotTo(rootCFrame * self.rootPart.CFrame:ToObjectSpace(self.rig:GetPivot()))
			self.humanoid:MoveTo(rootCFrame.Position)
		end
		if self.wakeRequested then
			self.wakeRequested = false
			return "idle"
		end
		task.wait(0.1)
	end
	return nil
end

function States.HandleTVEvent(self: any, generation: number): string?
	local active = runEvent(self, "tvEvent", generation, function()
		TVEvent.Run(self.context, function()
			return self:IsActive("tvEvent", generation)
		end)
	end)
	return active and "idle" or nil
end

function States.HandleActivity(self: any, generation: number): string?
	local spot = self.activitySpot
	self.activitySpot = nil
	if not spot then
		return self:IsActive("activity", generation) and "roaming" or nil
	end
	local active = runEvent(self, "activity", generation, function()
		ActivitySpot.Run(self.context, spot, function()
			return self:IsActive("activity", generation)
		end)
	end)
	return active and "roaming" or nil
end

function States.HandleStunned(self: any, generation: number): string?
	self.perception:ForgetTarget()
	self.perception:ClearCues()
	self.humanoid:MoveTo(self.rootPart.Position)
	self.humanoid.WalkSpeed = 0
	self.humanoid.AutoRotate = false
	self.presentation:SetEmotion("shocked")
	self.presentation:Play("Shocked")
	self.presentation:GetSound("gasp"):Play()
	Replication.Cue("gasp")

	local finished = self:WaitActive("stunned", generation, self.stunSeconds)
	self.humanoid.AutoRotate = true
	self.humanoid.WalkSpeed = Config.RoamWalkSpeed
	self.presentation:SetEmotion("normal")
	return finished and "idle" or nil
end

function States.HandleCarEvent(self: any, generation: number): string?
	local awaySeconds = self.tripAwaySeconds
	self.tripAwaySeconds = nil
	if not Config.CarEventEnabled and not awaySeconds then
		return self:IsActive("carEvent", generation) and "idle" or nil
	end
	self.context.blackboard.tripAwaySeconds = awaySeconds
	local active = runEvent(self, "carEvent", generation, function()
		CarEvent.Run(self.context, function()
			return self:IsActive("carEvent", generation)
		end)
	end)
	return active and "idle" or nil
end

return States
