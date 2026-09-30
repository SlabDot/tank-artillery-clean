--!strict
--!optimize 2

local Common = require(script.Parent.Common)
local Config = require(script.Parent.Parent.Config)
local Diagnostics = require(script.Parent.Parent.Diagnostics)
local Types = require(script.Parent.Parent.Types)

type ActivityChoice = Types.ActivityChoice
type AmbientPlan = Common.AmbientPlan
type RouteNode = Types.RouteNode
type StrategicIntent = Types.StrategicIntent

local AMBIENT_ROUTE_SEQUENCE = table.freeze({
	"HouseRing",
	"IndoorGround",
	"OuterRing",
	"IndoorMiddle",
	"OuterRing",
})

local contains = Common.Contains
local getPathResult = Common.GetPathResult

local AmbientPlans = {}

local function createStagingPlan(self: any, nodeId: string, details: {[string]: any}): AmbientPlan
	local plan: AmbientPlan = {
		id = self.nextPlanId,
		phase = "ambient",
		nodeIds = {nodeId},
		nodeIndex = 1,
		isStaging = true,
	}
	self.nextPlanId += 1
	self.ambientPlan = plan
	details.planId = plan.id
	details.nodeId = nodeId
	Diagnostics.Record("stagingPlanCreated", details)
	return plan
end

function AmbientPlans.GetIndoorStagingCandidate(self: any, intent: StrategicIntent): RouteNode?
	local generation = self.generation
	if self.destroyed or intent.environment ~= "indoor" then
		return nil
	end

	local targetRouteId = intent.floor == "ground" and "IndoorGround" or "IndoorMiddle"
	local targetRoute: {RouteNode} = self.routeNetwork:GetRoute(targetRouteId)
	if #targetRoute == 0 then
		return nil
	end

	local targetNode = targetRoute[1]
	for _, node in targetRoute do
		if node.role == "Landing" then
			targetNode = node
			break
		end
	end

	local candidates: {RouteNode} = {}
	for _, node in self.routeNetwork:GetRoute("IndoorTransit") do
		table.insert(candidates, node)
	end
	if targetRouteId == "IndoorMiddle" then
		for _, node in self.routeNetwork:GetRoute("IndoorGround") do
			table.insert(candidates, node)
		end
	end
	for _, node in self.routeNetwork:GetRoute("HouseRing") do
		table.insert(candidates, node)
	end
	table.sort(candidates, function(left: RouteNode, right: RouteNode)
		return (left.position - targetNode.position).Magnitude
			< (right.position - targetNode.position).Magnitude
	end)

	local rootDistance = (self.rootPart.Position - targetNode.position).Magnitude
	for _, node in candidates do
		if self:IsNodeCooling(node.id)
			or contains(self.lastNodeIds, node.id)
			or (node.position - targetNode.position).Magnitude + 5 >= rootDistance
		then
			continue
		end
		if self.generation ~= generation then
			return nil
		end
		local waypoints, cost, result = getPathResult(self, node.position)
		if result == "cancelled" then
			return nil
		end
		if waypoints
			and cost
			and cost <= self.profile.MaxApproachPath
			and self.strategy:ValidateFixedRoute(node.position, waypoints)
		then
			return node
		end
	end

	return nil
end

function AmbientPlans.ShouldPrioritizeUpperFloor(self: any, intent: StrategicIntent): boolean
	if not intent.pressureEligible
		or intent.environment ~= "indoor"
		or intent.floor ~= "middle"
		or not self.ambientPlan
		or self.ambientPlan.isStaging
	then
		return false
	end

	local nodeId = self.ambientPlan.nodeIds[self.ambientPlan.nodeIndex]
	local node: RouteNode? = nodeId and self.routeNetwork:GetNode(nodeId) or nil
	if not node
		or node.routeId == "IndoorTransit"
		or node.routeId == "IndoorMiddle"
	then
		return false
	end

	if self.destroyed then
		return false
	end
	local plan = self.ambientPlan
	local cached = self.upperFloorCheck
	if cached and cached.plan == plan and cached.groupId == intent.groupId
		and (cached.pending or os.clock() < cached.expiresAt) then
		return cached.reachable
	end
	local generation = self.generation
	local check = {
		plan = plan,
		groupId = intent.groupId,
		pending = true,
		reachable = false,
		expiresAt = 0,
	}
	self.upperFloorCheck = check
	task.defer(function()
		if self.destroyed or self.upperFloorCheck ~= check then
			return
		end
		local succeeded, candidate = pcall(self.GetIndoorStagingCandidate, self, intent)
		if self.destroyed or self.generation ~= generation
			or self.upperFloorCheck ~= check or self.ambientPlan ~= plan then
			return
		end
		check.pending = false
		check.reachable = succeeded and candidate ~= nil
		check.expiresAt = os.clock() + self.profile.StrategicUpdateInterval
		if not succeeded then
			Diagnostics.Record("planningFailure", {phase = "upperFloor", reason = tostring(candidate)})
		end
	end)
	return false
end

function AmbientPlans.BuildStagingPlan(self: any, intent: StrategicIntent): AmbientPlan?
	if os.clock() < self:GetPressureDeferredUntil(intent) then
		return nil
	end
	if intent.environment == "indoor" then
		local candidate = self:GetIndoorStagingCandidate(intent)
		if not candidate then
			return nil
		end
		local verified = self:GetReachableNode({candidate}, nil, self.profile.MaxApproachPath)
		if not verified then
			return nil
		end
		return createStagingPlan(self, verified.id, {
			groupId = intent.groupId,
			floor = intent.floor,
			routeId = intent.floor == "ground" and "IndoorGround" or "IndoorMiddle",
		})
	end
	if intent.environment ~= "outdoor" then
		return nil
	end
	local route: {RouteNode} = self.routeNetwork:GetRoute("HouseRing")
	local gateway = self.routeNetwork:GetGateway(intent.sectorId)
	if not gateway or #route == 0 then
		return nil
	end

	local currentIndex = 1
	local currentDistance = math.huge
	local gatewayIndex = table.find(route, gateway) or 1
	for index, node in route do
		local distance = (self.rootPart.Position - node.position).Magnitude
		if distance < currentDistance then
			currentIndex = index
			currentDistance = distance
		end
	end
	if currentIndex == gatewayIndex then
		return nil
	end

	local clockwise = (gatewayIndex - currentIndex) % #route
	local counterClockwise = (currentIndex - gatewayIndex) % #route
	local direction = clockwise <= counterClockwise and 1 or -1
	for step = 1, math.min(3, #route - 1) do
		local index = ((currentIndex - 1 + step * direction) % #route) + 1
		local node = route[index]
		local verified = self:GetReachableNode({node}, nil, self.profile.MaxApproachPath)
		if verified then
			return createStagingPlan(self, verified.id, {
				groupId = intent.groupId,
				sector = intent.sectorId,
			})
		end
	end
	return nil
end

function AmbientPlans.BuildAmbientPlan(self: any): AmbientPlan?
	-- Choose a nearby entry point first. Cycling route names before considering
	-- reachability regularly selected another floor or the far side of the map,
	-- leaving Joe stationary while several doomed paths were evaluated.
	local routeCandidates = {}
	local seenRoutes: {[string]: boolean} = {}
	local minimumDistance = Config.WaypointArrivalRadius * 2

	for _, routeId in AMBIENT_ROUTE_SEQUENCE do
		if seenRoutes[routeId] then
			continue
		end
		seenRoutes[routeId] = true
		local route: {RouteNode} = self.routeNetwork:GetRoute(routeId)
		local bestIndex: number? = nil
		local bestScore = math.huge
		for index, node in route do
			if self:IsNodeCooling(node.id) or contains(self.lastNodeIds, node.id) then
				continue
			end
			local distance = (self.rootPart.Position - node.position).Magnitude
			if distance < minimumDistance then
				continue
			end
			local repeatPenalty = routeId == self.lastAmbientRouteId and 24 or 0
			local score = distance + repeatPenalty
			if score < bestScore then
				bestIndex = index
				bestScore = score
			end
		end
		if bestIndex then
			table.insert(routeCandidates, {
				routeId = routeId,
				route = route,
				startIndex = bestIndex,
				score = bestScore,
			})
		end
	end

	table.sort(routeCandidates, function(left, right)
		return left.score < right.score
	end)
	local selected = routeCandidates[1]
	if not selected then
		-- History is a variety hint, never a reason to freeze. Once every nearby
		-- node was used or cooled, forget history and retry on the next frame.
		table.clear(self.lastNodeIds)
		return nil
	end

	local routeId: string = selected.routeId
	local route: {RouteNode} = selected.route
	local startIndex: number = selected.startIndex
	local previousIndex = ((startIndex - 2) % #route) + 1
	local nextIndex = (startIndex % #route) + 1
	local previousDistance = (route[previousIndex].position - self.rootPart.Position).Magnitude
	local nextDistance = (route[nextIndex].position - self.rootPart.Position).Magnitude
	local direction = nextDistance <= previousDistance and 1 or -1

	local legCount = self.random:NextInteger(
		Config.StrategicAmbientLegMinimum,
		Config.StrategicAmbientLegMaximum
	)
	local nodeIds: {string} = {}
	for offset = 0, #route - 1 do
		if #nodeIds >= legCount then
			break
		end
		local index = ((startIndex - 1 + offset * direction) % #route) + 1
		local node = route[index]
		if not self:IsNodeCooling(node.id) and not contains(self.lastNodeIds, node.id) then
			table.insert(nodeIds, node.id)
		end
	end
	if #nodeIds == 0 then
		return nil
	end

	local plan: AmbientPlan = {
		id = self.nextPlanId,
		phase = "ambient",
		nodeIds = nodeIds,
		nodeIndex = 1,
	}
	self.nextPlanId += 1
	self.ambientPlan = plan
	self.lastAmbientRouteId = routeId
	Diagnostics.Record("ambientPlanCreated", {
		planId = plan.id,
		routeId = routeId,
		legCount = #nodeIds,
		entryDistance = selected.score,
	})
	return plan
end

function AmbientPlans.GetAmbientChoice(self: any, plan: AmbientPlan): ActivityChoice?
	if self.destroyed or self.ambientPlan ~= plan then
		return nil
	end
	local nodeId = plan.nodeIds[plan.nodeIndex]
	local node: RouteNode? = nodeId and self.routeNetwork:GetNode(nodeId) or nil
	if not node or self:IsNodeCooling(node.id) then
		self.ambientPlan = nil
		return nil
	end
	local waypoints, cost, result = getPathResult(self, node.position)
	if result == "cancelled" or self.ambientPlan ~= plan then
		return nil
	end
	self.routeNetwork:RecordPathResult(node.id, result, cost)
	local choiceContext: ActivityChoice = {
		key = "node:" .. node.id,
		state = "roaming",
		position = node.position,
		groupId = 0,
		duration = 0,
		planId = plan.id,
		phase = "ambient",
		nodeId = node.id,
		appliesPressure = false,
	}
	if not waypoints then
		self:RecordFailure(choiceContext, result)
		return nil
	end
	if not self.strategy:ValidateFixedRoute(node.position, waypoints) then
		self:AbortForSafety(choiceContext)
		return nil
	end
	local intent: StrategicIntent? = self.strategy:GetCurrentIntent()
	local choice: ActivityChoice = {
		key = "node:" .. node.id,
		state = "roaming",
		position = node.position,
		groupId = intent and intent.groupId or 0,
		-- Patrol nodes hand off immediately. Random dwell made navigation look as
		-- though it had stalled while the planner was actually waiting by design.
		duration = node.canDwell
			and Config.AmbientDwellMaximum > 0
			and self.random:NextNumber(
				Config.AmbientDwellMinimum,
				Config.AmbientDwellMaximum
			)
			or 0,
		planId = plan.id,
		phase = "ambient",
		nodeId = node.id,
		appliesPressure = false,
		cancelOnGroupChange = false,
		destinationSource = "authoredNode",
		preparedWaypoints = waypoints,
	}
	Diagnostics.Record("activitySelected", {
		planId = plan.id,
		groupId = choice.groupId,
		phase = "ambient",
		nodeId = node.id,
		position = node.position,
		destinationSource = "authoredNode",
	})
	return choice
end

return AmbientPlans
