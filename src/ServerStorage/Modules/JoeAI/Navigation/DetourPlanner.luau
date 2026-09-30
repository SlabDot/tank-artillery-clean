--!strict
--!optimize 2

-- Local recovery search run only after a physical stall. Rings of grounded samples around the agent
-- and the goal are linked into a small graph and searched with A*; edges are validated lazily under a
-- cast budget. An unreachable goal still yields the route to the closest reachable node ("partial").

local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Parent.Config)
local RouteMath = require(script.Parent.RouteMath)

export type Probe = {
	Clearance: number,
	Context: { Raycast: RaycastParams },
}

export type Request = {
	origin: Vector3,
	goal: Vector3,
	probe: Probe,
	shouldContinue: (() -> boolean)?,
	canWalk: (Vector3, Vector3) -> boolean,
	canJump: (Vector3, Vector3) -> boolean,
}

type Node = {
	position: Vector3,
	neighbors: { number },
}

type Graph = {
	nodes: { Node },
	indices: { [string]: number },
}

type Candidate = { index: number, distance: number }

local WALK = Enum.PathWaypointAction.Walk
local JUMP = Enum.PathWaypointAction.Jump
local MINIMUM_GROUND_NORMAL = 0.35
local SAMPLE_GROUND_OFFSET = 0.5
local CROSS_LINKS_PER_NODE = 4
local EDGE_KEY_STRIDE = 65536
local DIRECTION_COUNT = math.max(4, math.floor(Config.PathGoalSampleCount))
local SAMPLE_RADII = Config.PathDetourSampleRadii
local NEIGHBOR_RADIUS = Config.PathDetourNeighborRadius
local EXPANSION_BUDGET = Config.PathDetourExpansionBudget
local CAST_BUDGET = Config.PathDetourCastBudget
local JUMP_PENALTY = Config.PathDetourJumpPenalty
local PARTIAL_MINIMUM_GAIN = RouteMath.SafeNumber(Config.PathDetourPartialMinimumGain, 4, 0.5, 64)
local MAXIMUM_JUMP_DISTANCE = Config.PathMaximumJumpDistance
local GROUND_CAST = Vector3.new(0, -(Config.PathGroundCastDistance + SAMPLE_GROUND_OFFSET), 0)
local GROUND_LIFT = Vector3.new(0, SAMPLE_GROUND_OFFSET, 0)
local TIME_BUDGET = 0.5
local SLICE_DURATION = 0.003

local DetourPlanner = {}

local isActive = RouteMath.IsActive

local function nodeKey(position: Vector3): string
	return string.format(
		"%d:%d:%d",
		math.round(position.X * 2),
		math.round(position.Y * 2),
		math.round(position.Z * 2)
	)
end

local function groundSample(probe: Probe, raw: Vector3): Vector3?
	local ground = Workspace:Raycast(raw + GROUND_LIFT, GROUND_CAST, probe.Context.Raycast)

	if not ground or ground.Normal.Y < MINIMUM_GROUND_NORMAL or ground.Position.Y > raw.Y + SAMPLE_GROUND_OFFSET then
		return nil
	end

	return Vector3.new(raw.X, ground.Position.Y + probe.Clearance, raw.Z)
end

local function addNode(graph: Graph, position: Vector3): number
	local key = nodeKey(position)
	local existing = graph.indices[key]

	if existing then
		return existing
	end

	local index = #graph.nodes + 1
	graph.nodes[index] = { position = position, neighbors = {} }
	graph.indices[key] = index
	return index
end

local function link(graph: Graph, first: number?, second: number?)
	if not first or not second or first == second then
		return
	end

	local nodes = graph.nodes

	if not table.find(nodes[first].neighbors, second) then
		table.insert(nodes[first].neighbors, second)
	end

	if not table.find(nodes[second].neighbors, first) then
		table.insert(nodes[second].neighbors, first)
	end
end

local function addSampleFamily(graph: Graph, request: Request, center: Vector3, centerIndex: number): ({ number }?, string)
	local family = { centerIndex }
	local previousOnSpoke: { number } = table.create(DIRECTION_COUNT, centerIndex)
	local previousRing: { number? }? = nil

	for _, radius in SAMPLE_RADII do
		if not isActive(request.shouldContinue) then
			return nil, "cancelled"
		end

		local ring: { number? } = table.create(DIRECTION_COUNT)

		for direction = 1, DIRECTION_COUNT do
			local angle = (direction - 1) / DIRECTION_COUNT * math.pi * 2
			local offset = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
			local position = groundSample(request.probe, center + offset)

			if position then
				local index = addNode(graph, position)
				ring[direction] = index

				if not table.find(family, index) then
					table.insert(family, index)
				end

				link(graph, previousOnSpoke[direction], index)
				previousOnSpoke[direction] = index
			end
		end

		for direction = 1, DIRECTION_COUNT do
			local nextDirection = direction % DIRECTION_COUNT + 1
			link(graph, ring[direction], ring[nextDirection])

			if previousRing then
				link(graph, previousRing[direction], ring[nextDirection])
				link(graph, previousRing[nextDirection], ring[direction])
			end
		end

		previousRing = ring
	end

	return family, "success"
end

local function byDistanceThenIndex(left: Candidate, right: Candidate): boolean
	if left.distance == right.distance then
		return left.index < right.index
	end

	return left.distance < right.distance
end

local function addCrossLinks(graph: Graph, firstFamily: { number }, secondFamily: { number })
	local nodes = graph.nodes
	local candidates: { Candidate } = {}

	for _, firstIndex in firstFamily do
		table.clear(candidates)
		local firstPosition = nodes[firstIndex].position

		for _, secondIndex in secondFamily do
			if firstIndex ~= secondIndex then
				local distance = (nodes[secondIndex].position - firstPosition).Magnitude

				if distance <= NEIGHBOR_RADIUS then
					table.insert(candidates, { index = secondIndex, distance = distance })
				end
			end
		end

		table.sort(candidates, byDistanceThenIndex)

		for candidate = 1, math.min(CROSS_LINKS_PER_NODE, #candidates) do
			link(graph, firstIndex, candidates[candidate].index)
		end
	end
end

local function makeEdgeProbe(request: Request, graph: Graph)
	local cache: { [number]: Enum.PathWaypointAction | false } = {}
	local casts = 0

	return function(first: number, second: number): Enum.PathWaypointAction | false
		local key = first * EDGE_KEY_STRIDE + second
		local cached = cache[key]

		if cached ~= nil then
			return cached
		end

		if casts >= CAST_BUDGET then
			return false
		end

		local origin = graph.nodes[first].position
		local target = graph.nodes[second].position
		local result: Enum.PathWaypointAction | false = false

		casts += 1
		local walked, canWalk = pcall(request.canWalk, origin, target)

		if walked and canWalk == true then
			result = WALK
		elseif RouteMath.HorizontalDistance(origin, target) <= MAXIMUM_JUMP_DISTANCE then
			casts += 1
			local jumped, canJump = pcall(request.canJump, origin, target)

			if jumped and canJump == true then
				result = JUMP
			end
		end

		cache[key] = result
		return result
	end
end

-- Ties break on node index so the search is deterministic.
local function heapLess(heap: { number }, scores: { number }, first: number, second: number): boolean
	local firstIndex = heap[first]
	local secondIndex = heap[second]
	local firstScore = scores[firstIndex]
	local secondScore = scores[secondIndex]
	return firstScore < secondScore or (firstScore == secondScore and firstIndex < secondIndex)
end

-- Re-pushing an index already in the heap sifts it up in place (decrease-key) instead of duplicating it.
local function heapPush(heap: { number }, scores: { number }, index: number)
	local child = table.find(heap, index)
	if not child then
		table.insert(heap, index)
		child = #heap
	end
	while child > 1 do
		local parent = child // 2
		if not heapLess(heap, scores, child, parent) then
			break
		end
		heap[child], heap[parent] = heap[parent], heap[child]
		child = parent
	end
end

local function heapPop(heap: { number }, scores: { number }): number?
	local size = #heap

	if size == 0 then
		return nil
	end

	local top = heap[1]
	heap[1] = heap[size]
	heap[size] = nil
	size -= 1

	local parent = 1

	while true do
		local left = parent * 2
		local right = left + 1
		local best = parent

		if left <= size and heapLess(heap, scores, left, best) then
			best = left
		end

		if right <= size and heapLess(heap, scores, right, best) then
			best = right
		end

		if best == parent then
			break
		end

		heap[parent], heap[best] = heap[best], heap[parent]
		parent = best
	end

	return top
end

local function reconstruct(
	graph: Graph,
	startIndex: number,
	goalIndex: number,
	cameFrom: { [number]: number },
	cameAction: { [number]: Enum.PathWaypointAction },
	clearance: number
): { PathWaypoint }?
	local reverse: { number } = {}
	local current = goalIndex

	while current ~= startIndex do
		local previous = cameFrom[current]

		if not previous or #reverse > #graph.nodes then
			return nil
		end

		table.insert(reverse, current)
		current = previous
	end

	local waypoints: { PathWaypoint } = table.create(#reverse)

	for position = #reverse, 1, -1 do
		local index = reverse[position]
		local center = graph.nodes[index].position
		local action = cameAction[index] or WALK
		table.insert(
			waypoints,
			PathWaypoint.new(
				Vector3.new(center.X, center.Y - clearance, center.Z),
				action,
				if action == JUMP then "JumpLanding" else ""
			)
		)
	end

	return waypoints
end

local function search(graph: Graph, request: Request, startIndex: number, goalIndex: number): ({ PathWaypoint }?, string)
	local nodes = graph.nodes
	local goalPosition = nodes[goalIndex].position
	local probeEdge = makeEdgeProbe(request, graph)
	local heap: { number } = {}
	local startDistance = (goalPosition - nodes[startIndex].position).Magnitude
	local gScore: { number } = { [startIndex] = 0 }
	local fScore: { number } = { [startIndex] = startDistance }
	local closed: { [number]: boolean } = {}
	local cameFrom: { [number]: number } = {}
	local cameAction: { [number]: Enum.PathWaypointAction } = {}
	local expansions = 0
	local bestIndex = startIndex
	local bestDistance = startDistance

	-- Every closed node was reached through validated edges, so the closest one
	-- is a safe destination when the goal itself turns out to be unreachable.
	local function partial(failure: string): ({ PathWaypoint }?, string)
		if bestIndex == startIndex or startDistance - bestDistance < PARTIAL_MINIMUM_GAIN then
			return nil, failure
		end

		local route = reconstruct(graph, startIndex, bestIndex, cameFrom, cameAction, request.probe.Clearance)
		return route, route and "partial" or failure
	end

	heapPush(heap, fScore, startIndex)

	while expansions < EXPANSION_BUDGET do
		if not isActive(request.shouldContinue) then
			return nil, "cancelled"
		end

		local current = heapPop(heap, fScore)

		if not current then
			return partial("noDetour")
		end

		if closed[current] then
			continue
		end

		if current == goalIndex then
			local route = reconstruct(graph, startIndex, goalIndex, cameFrom, cameAction, request.probe.Clearance)
			return route, route and "success" or "noDetour"
		end

		closed[current] = true
		expansions += 1

		local currentPosition = nodes[current].position
		local currentScore = gScore[current]
		local currentDistance = (goalPosition - currentPosition).Magnitude

		if currentDistance < bestDistance then
			bestDistance = currentDistance
			bestIndex = current
		end

		for _, neighbor in nodes[current].neighbors do
			if closed[neighbor] then
				continue
			end

			local action = probeEdge(current, neighbor)

			if not action then
				continue
			end

			local neighborPosition = nodes[neighbor].position
			local tentative = currentScore
				+ (neighborPosition - currentPosition).Magnitude
				+ (if action == JUMP then JUMP_PENALTY else 0)

			if tentative + RouteMath.Epsilon < (gScore[neighbor] or math.huge) then
				cameFrom[neighbor] = current
				cameAction[neighbor] = action
				gScore[neighbor] = tentative
				fScore[neighbor] = tentative + (goalPosition - neighborPosition).Magnitude
				heapPush(heap, fScore, neighbor)
			end
		end
	end

	return partial("budgetExceeded")
end

function DetourPlanner.Compute(original: Request): ({ PathWaypoint }?, string)
	local request = table.clone(original)
	local originalCheck = original.shouldContinue
	local deadline = os.clock() + TIME_BUDGET
	local slice = os.clock()
	local expired = false

	-- Yield every few milliseconds so a worst-case search never stalls the server frame.
	request.shouldContinue = function(): boolean
		if not isActive(originalCheck) then
			return false
		end
		local now = os.clock()
		if now >= deadline then
			expired = true
			return false
		end
		if now - slice >= SLICE_DURATION then
			task.wait()
			slice = os.clock()
			if slice >= deadline then
				expired = true
				return false
			end
			return isActive(originalCheck)
		end
		return true
	end
	local function failure(reason: string): ({ PathWaypoint }?, string)
		return nil, if expired then "budgetExceeded" else reason
	end
	if not isActive(request.shouldContinue) then
		return failure("cancelled")
	end

	local graph: Graph = { nodes = {}, indices = {} }
	local startIndex = addNode(graph, request.origin)
	local goalIndex = addNode(graph, request.goal)
	if startIndex == goalIndex then
		return {}, "success"
	end
	local startFamily, reason = addSampleFamily(graph, request, request.origin, startIndex)
	if not startFamily then
		return failure(reason)
	end
	local goalFamily, goalReason = addSampleFamily(graph, request, request.goal, goalIndex)
	if not goalFamily then
		return failure(goalReason)
	end

	addCrossLinks(graph, startFamily, goalFamily)
	local route, result = search(graph, request, startIndex, goalIndex)
	if expired then
		return nil, "budgetExceeded"
	end
	return route, result
end

return table.freeze(DetourPlanner)
