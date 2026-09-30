--!strict
--!optimize 2

-- // Roblox Services

local Workspace = game:GetService("Workspace")

-- // Imports

local Types = require(script.Parent.Types)

-- // Types

type NavigationResult = Types.NavigationResult

export type RouteNode = {
	id: string,
	routeId: string,
	order: number,
	sectorId: string,
	role: string,
	environment: string,
	floor: string,
	canDwell: boolean,
	instance: BasePart,
	position: Vector3,
}

type CachedPath = {
	cost: number?,
	result: NavigationResult,
	expiresAt: number,
}

-- // Constants

local SECTOR_CENTER = Vector3.new(40, 0, 230)
local SECTOR_HYSTERESIS = 12
local VALID_SECTORS: {[string]: boolean} = table.freeze({north = true, east = true, south = true, west = true}) :: {[string]: boolean}
local PATH_CACHE_DURATION = 3

-- // Main

local RouteNetwork = {}
RouteNetwork.__index = RouteNetwork

-- // Local Methods

local function readNode(instance: BasePart): RouteNode
	local id = instance:GetAttribute("NodeId")
	local routeId = instance:GetAttribute("RouteId")
	local order = instance:GetAttribute("RouteOrder")
	local sectorId = instance:GetAttribute("SectorId")
	local role = instance:GetAttribute("Role")
	local environment = instance:GetAttribute("Environment")
	local floor = instance:GetAttribute("Floor")
	local canDwell = instance:GetAttribute("CanDwell")
	assert(type(id) == "string", instance:GetFullName() .. " missing NodeId")
	assert(type(routeId) == "string", instance:GetFullName() .. " missing RouteId")
	assert(type(order) == "number", instance:GetFullName() .. " missing RouteOrder")
	assert(type(sectorId) == "string", instance:GetFullName() .. " missing SectorId")
	assert(type(role) == "string", instance:GetFullName() .. " missing Role")
	assert(type(environment) == "string", instance:GetFullName() .. " missing Environment")
	assert(type(floor) == "string", instance:GetFullName() .. " missing Floor")
	assert(type(canDwell) == "boolean", instance:GetFullName() .. " missing CanDwell")
	return {
		id = id,
		routeId = routeId,
		order = order,
		sectorId = sectorId,
		role = role,
		environment = environment,
		floor = floor,
		canDwell = canDwell,
		instance = instance,
		position = instance.Position,
	}
end

local function getRawSector(position: Vector3): string
	local offset = position - SECTOR_CENTER
	if math.abs(offset.X) > math.abs(offset.Z) then
		return offset.X >= 0 and "east" or "west"
	end
	return offset.Z >= 0 and "south" or "north"
end

local function getSectorAxis(position: Vector3, sector: string): number
	local offset = position - SECTOR_CENTER
	if sector == "east" then
		return offset.X
	elseif sector == "west" then
		return -offset.X
	elseif sector == "south" then
		return offset.Z
	end
	return -offset.Z
end

-- // Public Methods

function RouteNetwork.new(): any
	local routes = Workspace.PathfindingPoints.StrategicRoutes
	local nodes: {RouteNode} = {}
	local byId: {[string]: RouteNode} = {}
	local byRoute: {[string]: {RouteNode}} = {}

	local function register(instance: Instance)
		if not instance:IsA("BasePart") then
			return
		end
		local node = readNode(instance)
		assert(not byId[node.id], "Duplicate strategic NodeId: " .. node.id)
		byId[node.id] = node
		table.insert(nodes, node)
		byRoute[node.routeId] = byRoute[node.routeId] or {}
		table.insert(byRoute[node.routeId], node)
	end

	for _, instance in routes:GetDescendants() do
		register(instance)
	end
	for _, instance in Workspace.PathfindingPoints.Roaming:GetChildren() do
		register(instance)
	end
	for _, routeNodes in byRoute do
		table.sort(routeNodes, function(left: RouteNode, right: RouteNode)
			return left.order < right.order
		end)
	end

	return setmetatable({
		nodes = nodes,
		byId = byId,
		byRoute = byRoute,
		pathCache = {},
	}, RouteNetwork)
end

function RouteNetwork.GetSector(self: any, position: Vector3, previousSector: string?): string
	local candidate = getRawSector(position)
	if not previousSector or not VALID_SECTORS[previousSector] or previousSector == candidate then
		return candidate
	end
	local candidateAxis = getSectorAxis(position, candidate)
	local previousAxis = getSectorAxis(position, previousSector)
	if candidateAxis < previousAxis + SECTOR_HYSTERESIS then
		return previousSector
	end
	return candidate
end

function RouteNetwork.GetNode(self: any, nodeId: string): RouteNode?
	return self.byId[nodeId]
end

function RouteNetwork.GetNodes(self: any): {RouteNode}
	return table.clone(self.nodes)
end

function RouteNetwork.GetRoute(self: any, routeId: string, sectorId: string?): {RouteNode}
	local result: {RouteNode} = {}
	for _, node in self.byRoute[routeId] or {} do
		if not sectorId or node.sectorId == sectorId then
			table.insert(result, node)
		end
	end
	return result
end

function RouteNetwork.GetGateway(self: any, sectorId: string): RouteNode?
	for _, node in self.byRoute.HouseRing or {} do
		if node.sectorId == sectorId and node.role == "Gateway" then
			return node
		end
	end
	return nil
end

function RouteNetwork.GetAmbientNodes(self: any): {RouteNode}
	local result: {RouteNode} = {}
	for _, routeId in {"IndoorGround", "IndoorMiddle", "HouseRing", "OuterRing"} do
		for _, node in self.byRoute[routeId] or {} do
			table.insert(result, node)
		end
	end
	return result
end

function RouteNetwork.GetRetreatNodes(self: any, origin: Vector3): {RouteNode}
	local result = self:GetRoute("HouseRing")
	table.sort(result, function(left: RouteNode, right: RouteNode)
		return (left.position - origin).Magnitude > (right.position - origin).Magnitude
	end)
	return result
end

function RouteNetwork.GetSearchNodes(
	self: any,
	origin: Vector3,
	count: number,
	visited: {[string]: boolean}
): {RouteNode}
	local candidates: {RouteNode} = {}
	for _, node in self.nodes do
		if not visited[node.id] and (node.position - origin).Magnitude <= 110 then
			table.insert(candidates, node)
		end
	end
	table.sort(candidates, function(left: RouteNode, right: RouteNode)
		return (left.position - origin).Magnitude < (right.position - origin).Magnitude
	end)
	local result: {RouteNode} = {}
	for index = 1, math.min(count, #candidates) do
		table.insert(result, candidates[index])
	end
	return result
end

function RouteNetwork.GetPathCost(self: any, nodeId: string): (number?, NavigationResult?)
	local cached: CachedPath? = self.pathCache[nodeId]
	if not cached or os.clock() >= cached.expiresAt then
		self.pathCache[nodeId] = nil
		return nil, nil
	end
	return cached.cost, cached.result
end

function RouteNetwork.RecordPathResult(self: any, nodeId: string, result: NavigationResult, cost: number?)
	self.pathCache[nodeId] = {
		cost = cost,
		result = result,
		expiresAt = os.clock() + PATH_CACHE_DURATION,
	}
end

function RouteNetwork.Destroy(self: any)
	table.clear(self.nodes)
	table.clear(self.byId)
	table.clear(self.byRoute)
	table.clear(self.pathCache)
end

return RouteNetwork
