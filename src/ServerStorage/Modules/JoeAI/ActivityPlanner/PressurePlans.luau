--!strict
--!optimize 2

local Common = require(script.Parent.Common)
local Config = require(script.Parent.Parent.Config)
local Diagnostics = require(script.Parent.Parent.Diagnostics)
local Types = require(script.Parent.Parent.Types)

type ActivityChoice = Types.ActivityChoice
type PressureAuthorization = Common.PressureAuthorization
type PressurePlan = Common.PressurePlan
type RouteNode = Types.RouteNode
type StrategicIntent = Types.StrategicIntent

local contains = Common.Contains
local getPathResult = Common.GetPathResult

local PressurePlans = {}

local function getPressureDeferralKey(userId: number, sectorId: string): string
	return tostring(userId) .. ":" .. sectorId
end

function PressurePlans.GetPressureDeferredUntil(self: any, intent: StrategicIntent): number
	local now = os.clock()
	for key, deferredUntil in self.pressureDeferredUntilByMemberSector do
		if deferredUntil <= now then
			self.pressureDeferredUntilByMemberSector[key] = nil
		end
	end
	local deferredUntil = 0
	for _, userId in intent.memberUserIds do
		local key = getPressureDeferralKey(userId, intent.sectorId)
		deferredUntil = math.max(
			deferredUntil,
			self.pressureDeferredUntilByMemberSector[key] or 0
		)
	end
	return deferredUntil
end

function PressurePlans.DeferPressure(self: any, intent: StrategicIntent, reason: string)
	local deferredUntil = os.clock() + Config.StrategicPressureRetryDelay
	for _, userId in intent.memberUserIds do
		local key = getPressureDeferralKey(userId, intent.sectorId)
		self.pressureDeferredUntilByMemberSector[key] = math.max(
			self.pressureDeferredUntilByMemberSector[key] or 0,
			deferredUntil
		)
	end
	Diagnostics.Record("pressureDeferred", {
		groupId = intent.groupId,
		sector = intent.sectorId,
		reason = reason,
	})
end

function PressurePlans.GetSweepNodes(
	self: any,
	intent: StrategicIntent,
	routeId: string,
	approachNodeId: string
): {string}
	local route: {RouteNode} = self.routeNetwork:GetRoute(routeId)
	if #route == 0 then
		return {}
	end

	if routeId == "OuterRing" then
		local limit = math.min(self.profile.MaxSweepLegs, 1)
		if intent.territoryBand == "beyond" and intent.evidence == "none" then
			limit = 0
		end
		local result: {string} = {}
		for _, node in self.routeNetwork:GetRoute(routeId, intent.sectorId) do
			if #result >= limit then
				break
			end
			if node.id ~= approachNodeId
				and not self:IsNodeCooling(node.id)
				and not contains(self.lastNodeIds, node.id)
			then
				table.insert(result, node.id)
			end
		end
		return result
	end

	local startIndex = 1
	for index, node in route do
		if node.id == approachNodeId then
			startIndex = index
			break
		end
	end
	local direction = self.random:NextNumber() < 0.5 and -1 or 1
	local result: {string} = {}
	for _, sameSector in {true, false} do
		for offset = 1, #route - 1 do
			if #result >= self.profile.MaxSweepLegs then
				break
			end
			local index = ((startIndex - 1 + offset * direction) % #route) + 1
			local node = route[index]
			if (node.sectorId == intent.sectorId) == sameSector
				and node.id ~= approachNodeId
				and not self:IsNodeCooling(node.id)
				and not contains(self.lastNodeIds, node.id)
				and not contains(result, node.id)
			then
				table.insert(result, node.id)
			end
		end
	end
	return result
end

function PressurePlans.BuildPressurePlan(self: any, intent: StrategicIntent): PressurePlan?
	local now = os.clock()
	if not intent.pressureEligible
		or now < self:GetPressureDeferredUntil(intent)
	then
		return nil
	end

	local approachNode: RouteNode? = nil
	local routeId = "HouseRing"
	local pressureAllowed = true
	local approachCandidates: {RouteNode} = {}
	if intent.environment == "indoor" then
		routeId = intent.floor == "ground" and "IndoorGround" or "IndoorMiddle"
		approachCandidates = self.routeNetwork:GetRoute(routeId)
		if #approachCandidates == 0 then
			routeId = "IndoorGround"
			approachCandidates = self.routeNetwork:GetRoute(routeId)
		end
		pressureAllowed = intent.floor == "ground" or intent.floor == "middle"
		if intent.floor == "middle" and routeId == "IndoorMiddle" then
			table.sort(approachCandidates, function(left: RouteNode, right: RouteNode)
				if left.role == "Landing" then
					return false
				end
				if right.role == "Landing" then
					return true
				end
				return left.order < right.order
			end)
		end
	elseif intent.territoryBand == "core" then
		local gateway = self.routeNetwork:GetGateway(intent.sectorId)
		if gateway then
			table.insert(approachCandidates, gateway)
		end
		for _, node in self.routeNetwork:GetRoute(routeId, intent.sectorId) do
			if not gateway or node.id ~= gateway.id then
				table.insert(approachCandidates, node)
			end
		end
	else
		routeId = "OuterRing"
		approachCandidates = self.routeNetwork:GetRoute(routeId, intent.sectorId)
		if #approachCandidates == 2 and self.random:NextNumber() < 0.5 then
			approachCandidates[1], approachCandidates[2] = approachCandidates[2], approachCandidates[1]
		end
	end
	approachNode = self:GetReachableNode(
		approachCandidates,
		nil,
		self.profile.MaxApproachPath
	)
	if not approachNode then
		local uncappedApproach = self:GetReachableNode(approachCandidates, nil, nil)
		if uncappedApproach then
			return nil
		end
		local allCooling = #approachCandidates > 0
		for _, node in approachCandidates do
			if not self:IsNodeCooling(node.id) then
				allCooling = false
				break
			end
		end
		if allCooling then
			self.strategy:SetGroupUnreachable(intent.groupId, self.profile.FailedAreaCooldown)
		end
		self:DeferPressure(intent, allCooling and "cooling" or "unsafe")
		return nil
	end

	local sweepNodeIds = self:GetSweepNodes(intent, routeId, approachNode.id)

	local retreatNode: RouteNode? = nil
	for _, node in self.routeNetwork:GetRetreatNodes(approachNode.position) do
		if node.id == approachNode.id or contains(sweepNodeIds, node.id) or self:IsNodeCooling(node.id) then
			continue
		end
		local verified = self:GetReachableNode({node}, intent.groupId, nil)
		if verified then
			retreatNode = verified
			break
		end
	end
	if not retreatNode then
		self:DeferPressure(intent, "noRetreat")
		return nil
	end

	local authorization: PressureAuthorization
	if intent.evidence == "none" then
		authorization = "hidden"
	else
		authorization = intent.evidence
	end

	local plan: PressurePlan = {
		id = self.nextPlanId,
		groupId = intent.groupId,
		memberUserIds = table.clone(intent.memberUserIds),
		sectorId = intent.sectorId,
		phase = "approach",
		routeId = routeId,
		approachNodeId = approachNode.id,
		sweepNodeIds = sweepNodeIds,
		nodeIndex = 1,
		retreatNodeId = retreatNode.id,
		sweepDeadline = 0,
		authorization = authorization,
		pressureAllowed = pressureAllowed,
		pressureRecorded = false,
	}
	self.nextPlanId += 1
	self.currentPlan = plan
	self:RecordPhase(plan, "ambient", "approach")
	Diagnostics.Record("planCreated", {
		planId = plan.id,
		groupId = plan.groupId,
		sector = plan.sectorId,
		routeId = plan.routeId,
		authorization = plan.authorization,
	})
	return plan
end

function PressurePlans.GetPlanChoice(self: any, plan: PressurePlan, attempt: number?): ActivityChoice?
	if self.destroyed or self.currentPlan ~= plan or (attempt or 0) >= 8 then
		return nil
	end
	local nextAttempt = (attempt or 0) + 1
	local nodeId: string
	if plan.phase == "approach" then
		nodeId = plan.approachNodeId
	elseif plan.phase == "sweep" then
		if os.clock() >= plan.sweepDeadline or plan.nodeIndex > #plan.sweepNodeIds then
			self:SetPhase(plan, "disengage")
			nodeId = plan.retreatNodeId
		else
			nodeId = plan.sweepNodeIds[plan.nodeIndex]
		end
	elseif plan.phase == "disengage" then
		nodeId = plan.retreatNodeId
	else
		self.currentPlan = nil
		return nil
	end

	local node: RouteNode? = self.routeNetwork:GetNode(nodeId)
	if not node or self:IsNodeCooling(nodeId) then
		if plan.phase ~= "disengage" then
			self:SetPhase(plan, "disengage")
			return self:GetPlanChoice(plan, nextAttempt)
		end
		self.currentPlan = nil
		return nil
	end

	local waypoints, cost, result = getPathResult(self, node.position)
	if result == "cancelled" or self.currentPlan ~= plan then
		return nil
	end
	self.routeNetwork:RecordPathResult(node.id, result, cost)
	local choiceContext: ActivityChoice = {
		key = "node:" .. node.id,
		state = "roaming",
		position = node.position,
		groupId = plan.groupId,
		duration = 0,
		planId = plan.id,
		phase = plan.phase,
		nodeId = node.id,
		appliesPressure = false,
	}
	if not waypoints or not cost then
		self:RecordFailure(choiceContext, result)
		if self.currentPlan then
			return self:GetPlanChoice(self.currentPlan, nextAttempt)
		end
		return nil
	end
	if plan.phase ~= "disengage" and cost > self.profile.MaxApproachPath then
		self:SetPhase(plan, "disengage")
		return self:GetPlanChoice(plan, nextAttempt)
	end

	local safe: boolean
	if plan.phase == "disengage" then
		safe = self.strategy:ValidateRetreat(plan.groupId, node.position, waypoints)
	else
		safe = self.strategy:ValidateFixedRoute(node.position, waypoints)
	end
	if not safe then
		self:AbortForSafety(choiceContext)
		if self.currentPlan then
			return self:GetPlanChoice(self.currentPlan, nextAttempt)
		end
		return nil
	end

	local choice: ActivityChoice = {
		key = "node:" .. node.id,
		state = "roaming",
		position = node.position,
		groupId = plan.groupId,
		duration = 0,
		planId = plan.id,
		phase = plan.phase,
		nodeId = node.id,
		deadline = plan.phase == "sweep" and plan.sweepDeadline or nil,
		appliesPressure = false,
		memberUserIds = plan.memberUserIds,
		sectorId = plan.sectorId,
		cancelOnGroupChange = plan.phase ~= "disengage",
		destinationSource = "authoredNode",
		preparedWaypoints = waypoints,
	}
	Diagnostics.Record("activitySelected", {
		planId = plan.id,
		groupId = plan.groupId,
		sector = plan.sectorId,
		phase = plan.phase,
		nodeId = node.id,
		position = node.position,
		destinationSource = "authoredNode",
	})
	return choice
end

function PressurePlans.SelectAlternateRetreat(
	self: any,
	plan: PressurePlan,
	excludedNodeId: string?
): boolean
	for _, node in self.routeNetwork:GetRetreatNodes(self.rootPart.Position) do
		if node.id == excludedNodeId or self:IsNodeCooling(node.id) then
			continue
		end
		local verified = self:GetReachableNode({node}, plan.groupId, nil)
		if verified then
			plan.retreatNodeId = verified.id
			Diagnostics.Record("retreatReplanned", {
				planId = plan.id,
				groupId = plan.groupId,
				nodeId = verified.id,
			})
			return true
		end
	end
	return false
end

function PressurePlans.RequestDisengage(self: any, intent: StrategicIntent): boolean
	self:Interrupt()
	local retreatNode = self:GetReachableNode(
		self.routeNetwork:GetRetreatNodes(self.rootPart.Position),
		intent.groupId,
		nil
	)
	if not retreatNode then
		return false
	end
	local plan: PressurePlan = {
		id = self.nextPlanId,
		groupId = intent.groupId,
		memberUserIds = table.clone(intent.memberUserIds),
		sectorId = intent.sectorId,
		phase = "disengage",
		routeId = "HouseRing",
		approachNodeId = retreatNode.id,
		sweepNodeIds = {},
		nodeIndex = 1,
		retreatNodeId = retreatNode.id,
		sweepDeadline = 0,
		authorization = intent.evidence,
		pressureAllowed = false,
		pressureRecorded = true,
	}
	self.nextPlanId += 1
	self.currentPlan = plan
	self:RecordPhase(plan, "search", "disengage")
	return true
end

return PressurePlans
