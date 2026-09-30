--!strict
--!optimize 2

local AmbientPlans = require(script.AmbientPlans)
local Common = require(script.Common)
local Config = require(script.Parent.Config)
local Diagnostics = require(script.Parent.Diagnostics)
local Diversions = require(script.Diversions)
local PressurePlans = require(script.PressurePlans)
local Types = require(script.Parent.Types)

type ActivityChoice = Types.ActivityChoice
type AmbientPlan = Common.AmbientPlan
type DifficultyProfile = Types.DifficultyProfile
type NavigationResult = Types.NavigationResult
type PressurePhase = Types.PressurePhase
type PressurePlan = Common.PressurePlan
type RouteNode = Types.RouteNode
type StrategicIntent = Types.StrategicIntent

local contains = Common.Contains
local getPathResult = Common.GetPathResult

local ActivityPlanner = {}
ActivityPlanner.__index = ActivityPlanner

for _, methods in {AmbientPlans, Diversions, PressurePlans} :: {{[string]: any}} do
	for name, method in methods do
		ActivityPlanner[name] = method
	end
end

function ActivityPlanner.new(
	rootPart: BasePart,
	navigation: any,
	strategy: any,
	profile: DifficultyProfile,
	routeNetwork: any
): any
	local configuredSeed = Diagnostics.GetSeed()
	return setmetatable({
		rootPart = rootPart,
		navigation = navigation,
		strategy = strategy,
		profile = profile,
		routeNetwork = routeNetwork,
		currentPlan = nil,
		ambientPlan = nil,
		generation = 0,
		destroyed = false,
		upperFloorCheck = nil,
		nextPlanId = 1,
		lastAmbientRouteId = nil,
		pressureDeferredUntilByMemberSector = {},
		lastNodeIds = {},
		lastUsed = {},
		failedUntilByNode = {},
		spotUsedAt = setmetatable({}, {__mode = "k"}),
		random = configuredSeed and Random.new(configuredSeed + 101) or Random.new(),
	}, ActivityPlanner)
end

function ActivityPlanner.IsNodeCooling(self: any, nodeId: string): boolean
	return os.clock() < (self.failedUntilByNode[nodeId] or 0)
end

function ActivityPlanner.PushNodeHistory(self: any, nodeId: string)
	table.insert(self.lastNodeIds, nodeId)
	while #self.lastNodeIds > Config.StrategicRouteHistorySize do
		table.remove(self.lastNodeIds, 1)
	end
end

function ActivityPlanner.RecordPhase(
	self: any,
	plan: PressurePlan,
	fromPhase: PressurePhase,
	toPhase: PressurePhase
)
	Diagnostics.Record("phaseChanged", {
		from = fromPhase,
		to = toPhase,
		groupId = plan.groupId,
		sector = plan.sectorId,
		memberUserIds = plan.memberUserIds,
		planId = plan.id,
	})
end

function ActivityPlanner.SetPhase(self: any, plan: PressurePlan, phase: PressurePhase)
	local previous = plan.phase
	if previous == phase then
		return
	end
	plan.phase = phase
	self:RecordPhase(plan, previous, phase)
end

function ActivityPlanner.GetReachableNode(
	self: any,
	nodes: {RouteNode},
	requireRetreatForGroupId: number?,
	maximumCost: number?
): (RouteNode?, number?)
	local generation = self.generation
	for _, node in nodes do
		if self.destroyed or self.generation ~= generation then
			return nil, nil
		end
		if self:IsNodeCooling(node.id)
			or (not requireRetreatForGroupId and contains(self.lastNodeIds, node.id))
		then
			continue
		end
		local waypoints, cost, result = getPathResult(self, node.position)
		if result == "cancelled" then
			return nil, nil
		end
		self.routeNetwork:RecordPathResult(node.id, result, cost)
		if not waypoints or not cost then
			self.failedUntilByNode[node.id] = os.clock() + self.profile.FailedAreaCooldown
			Diagnostics.Record("navigationFailure", {
				nodeId = node.id,
				result = result,
				phase = requireRetreatForGroupId and "disengage" or "selection",
			})
			continue
		end
		if maximumCost and cost > maximumCost then
			continue
		end
		local safe: boolean
		if requireRetreatForGroupId then
			safe = self.strategy:ValidateRetreat(requireRetreatForGroupId, node.position, waypoints)
		else
			safe = self.strategy:ValidateFixedRoute(node.position, waypoints)
		end
		if safe then
			return node, cost
		end
	end
	return nil, nil
end

function ActivityPlanner.Select(self: any): ActivityChoice?
	if self.destroyed then
		return nil
	end
	local generation = self.generation
	if self.currentPlan then
		return self:GetPlanChoice(self.currentPlan)
	end
	local intent: StrategicIntent? = self.strategy:GetCurrentIntent()
	-- Checked before resuming a patrol plan so a visit can land between any two legs; the
	-- interrupted plan is kept and picks up where it left off.
	local spotChoice = self:SelectSpot(intent)
	if self.destroyed or self.generation ~= generation then
		return nil
	end
	if spotChoice then
		return spotChoice
	end
	if self.ambientPlan then
		return self:GetAmbientChoice(self.ambientPlan)
	end

	if intent and intent.pressureEligible then
		local pressurePlan = self:BuildPressurePlan(intent)
		if self.destroyed or self.generation ~= generation then
			return nil
		end
		if pressurePlan then
			return self:GetPlanChoice(pressurePlan)
		end
		local stagingPlan = self:BuildStagingPlan(intent)
		if self.destroyed or self.generation ~= generation then
			return nil
		end
		if stagingPlan then
			return self:GetAmbientChoice(stagingPlan)
		end
	end
	local eventChoice = self:SelectEvent(intent)
	if self.destroyed or self.generation ~= generation then
		return nil
	end
	if eventChoice then
		Diagnostics.Record("activitySelected", {
			groupId = eventChoice.groupId,
			phase = "ambient",
			position = eventChoice.position,
			destinationSource = "eventPoint",
			state = eventChoice.state,
		})
		return eventChoice
	end
	local ambientPlan = self:BuildAmbientPlan()
	return ambientPlan and self:GetAmbientChoice(ambientPlan) or nil
end

function ActivityPlanner.GetContinuityPosition(self: any): Vector3?
	-- Keep momentum while the next route is being validated. Existing plans are
	-- preferred; otherwise aim briefly at the nearest eligible authored node.
	local nodeId: string? = nil
	local ambientPlan: AmbientPlan? = self.ambientPlan
	if ambientPlan then
		nodeId = ambientPlan.nodeIds[ambientPlan.nodeIndex]
	end
	local pressurePlan: PressurePlan? = self.currentPlan
	if pressurePlan then
		if pressurePlan.phase == "approach" then
			nodeId = pressurePlan.approachNodeId
		elseif pressurePlan.phase == "sweep" then
			nodeId = pressurePlan.sweepNodeIds[pressurePlan.nodeIndex]
				or pressurePlan.retreatNodeId
		elseif pressurePlan.phase == "disengage" then
			nodeId = pressurePlan.retreatNodeId
		end
	end
	local plannedNode: RouteNode? = nodeId and self.routeNetwork:GetNode(nodeId) or nil
	if plannedNode and not self:IsNodeCooling(plannedNode.id) then
		return plannedNode.position
	end

	local bestPosition: Vector3? = nil
	local bestScore = math.huge
	for _, node in self.routeNetwork:GetAmbientNodes() do
		if self:IsNodeCooling(node.id) then
			continue
		end
		local distance = (node.position - self.rootPart.Position).Magnitude
		if distance <= Config.WaypointArrivalRadius * 2 then
			continue
		end
		local historyPenalty = contains(self.lastNodeIds, node.id) and 20 or 0
		local score = distance + historyPenalty
		if score < bestScore then
			bestScore = score
			bestPosition = node.position
		end
	end
	return bestPosition
end

function ActivityPlanner.MarkUsed(self: any, choice: ActivityChoice)
	self.lastUsed[choice.key] = os.clock()
	if choice.nodeId then
		self:PushNodeHistory(choice.nodeId)
	end
end

function ActivityPlanner.Complete(self: any, choice: ActivityChoice): (boolean, boolean)
	if not choice.planId then
		return false, false
	end

	local pressurePlan: PressurePlan? = self.currentPlan
	if pressurePlan and pressurePlan.id == choice.planId then
		if pressurePlan.phase == "approach" then
			if pressurePlan.pressureAllowed then
				pressurePlan.sweepDeadline = os.clock() + self.profile.SweepDuration
				self:SetPhase(pressurePlan, "sweep")
				local startsPressure = not pressurePlan.pressureRecorded
				pressurePlan.pressureRecorded = true
				return true, startsPressure
			end
			self.strategy:SetGroupUnreachable(
				pressurePlan.groupId,
				self.profile.FailedAreaCooldown
			)
			self:SetPhase(pressurePlan, "disengage")
			return true, false
		elseif pressurePlan.phase == "sweep" then
			pressurePlan.nodeIndex += 1
			if pressurePlan.nodeIndex > #pressurePlan.sweepNodeIds
				or os.clock() >= pressurePlan.sweepDeadline
			then
				self:SetPhase(pressurePlan, "disengage")
			end
			return true, false
		elseif pressurePlan.phase == "disengage" then
			self:SetPhase(pressurePlan, "cooldown")
			self.currentPlan = nil
			return false, false
		end
	end

	local ambientPlan: AmbientPlan? = self.ambientPlan
	if ambientPlan and ambientPlan.id == choice.planId then
		ambientPlan.nodeIndex += 1
		if ambientPlan.nodeIndex <= #ambientPlan.nodeIds then
			return true, false
		end
		self.ambientPlan = nil
	end
	return false, false
end

function ActivityPlanner.AbortForSafety(self: any, choice: ActivityChoice)
	Diagnostics.Record("safetyCancelled", {
		groupId = choice.groupId,
		planId = choice.planId,
		phase = choice.phase,
		nodeId = choice.nodeId,
	})
	local pressurePlan: PressurePlan? = self.currentPlan
	if pressurePlan and choice.planId == pressurePlan.id then
		if pressurePlan.phase == "disengage" then
			if not self:SelectAlternateRetreat(pressurePlan, choice.nodeId) then
				self.currentPlan = nil
			end
		else
			self:SetPhase(pressurePlan, "disengage")
		end
		return
	end

	local ambientPlan: AmbientPlan? = self.ambientPlan
	if ambientPlan and choice.planId == ambientPlan.id then
		self.ambientPlan = nil
		local intent: StrategicIntent? = self.strategy:GetCurrentIntent()
		if intent then
			self:RequestDisengage(intent)
		end
	end
end

function ActivityPlanner.RecordFailure(
	self: any,
	choice: ActivityChoice,
	result: NavigationResult
)
	if result == "cancelled" or self.destroyed then
		return
	end
	if choice.nodeId then
		self.failedUntilByNode[choice.nodeId] = os.clock() + self.profile.FailedAreaCooldown
	end
	Diagnostics.Record("navigationFailure", {
		groupId = choice.groupId,
		planId = choice.planId,
		phase = choice.phase,
		nodeId = choice.nodeId,
		result = result,
	})

	local pressurePlan: PressurePlan? = self.currentPlan
	if pressurePlan and choice.planId == pressurePlan.id then
		if pressurePlan.phase == "disengage" then
			if not self:SelectAlternateRetreat(pressurePlan, choice.nodeId) then
				self.strategy:SetGroupUnreachable(
					pressurePlan.groupId,
					self.profile.FailedAreaCooldown
				)
				self.currentPlan = nil
			end
		else
			self:SetPhase(pressurePlan, "disengage")
		end
	end
	local ambientPlan: AmbientPlan? = self.ambientPlan
	if ambientPlan and choice.planId == ambientPlan.id then
		self.ambientPlan = nil
	end
end

function ActivityPlanner.Interrupt(self: any)
	self.generation += 1
	self.upperFloorCheck = nil
	self.currentPlan = nil
	self.ambientPlan = nil
end

function ActivityPlanner.GetCurrentPhase(self: any): string?
	if self.currentPlan then
		return self.currentPlan.phase
	end
	if self.ambientPlan then
		return "ambient"
	end
	return nil
end

function ActivityPlanner.Destroy(self: any)
	if self.destroyed then
		return
	end
	self.destroyed = true
	self:Interrupt()
	table.clear(self.pressureDeferredUntilByMemberSector)
	table.clear(self.lastNodeIds)
	table.clear(self.lastUsed)
	table.clear(self.failedUntilByNode)
end

return ActivityPlanner
