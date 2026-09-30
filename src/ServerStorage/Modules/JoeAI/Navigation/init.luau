--!nonstrict
--!optimize 2

local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Config)
local Planner = require(script.PathPlanner)
local Follower = require(script.PathFollower)
local Math = require(script.RouteMath)
local RouteRunner = require(script.RouteRunner)

export type NavigationResult = "arrived" | "cancelled" | "noPath" | "stuck"
export type Navigation = any
export type RouteMetrics = any

local Navigation = {}
Navigation.__index = Navigation

function Navigation.new(humanoid, root)
	local planner = Planner.new(root.Parent, humanoid, root)
	return setmetatable({
		_humanoid = humanoid,
		_rootPart = root,
		_token = 0,
		_destroyed = false,
		_planner = planner,
		_follower = Follower.new(humanoid, root, planner),
		_revision = 0,
		_lastRouteMetrics = nil,
		_debugFolder = nil,
		_preview = {},
		_prepared = setmetatable({}, { __mode = "k" }),
	}, Navigation)
end

function Navigation:IsTokenActive(token)
	return not self._destroyed
		and self._token == token
		and self._rootPart.Parent ~= nil
		and self._humanoid.Health > 0
end

function Navigation:NewToken()
	self:Cancel()
	return self._token
end

function Navigation:GetToken()
	return self._token
end

function Navigation:Cancel()
	self._token += 1
	self._follower:Clear(true)
	self:ClearDebugPath()
end

function Navigation:CanTraverseBetween(from, target, clearEnd, wide)
	local ok, clear = pcall(self._planner.WalkBetween, self._planner, from, target, clearEnd, wide)
	return ok and clear == true
end

function Navigation:State(state, goal, index)
	local root = self._rootPart
	if not root.Parent then
		return
	end
	if root:GetAttribute("NavigationState") ~= state then
		root:SetAttribute("NavigationState", state)
	end
	if goal then
		root:SetAttribute("NavigationGoal", goal)
	end
	if index then
		root:SetAttribute("NavigationWaypoint", index)
	end
end

function Navigation:Capture(plan)
	self._revision += 1
	local metrics = table.clone(plan.metrics)
	metrics.revision = self._revision
	metrics.requestedGoal, metrics.resolvedGoal = plan.requestedGoal, plan.resolvedGoal
	metrics.isDirect, metrics.isFallback, metrics.isPartial = plan.isDirect, plan.isFallback, false
	metrics.entryIndex, metrics.direction = plan.entryIndex, metrics.initialDirection
	self._lastRouteMetrics = metrics
	self:DrawDebugPath(plan.waypoints)
end

function Navigation:GetDebugRoute()
	local plan = self._follower.plan
	return plan and plan.waypoints, self._follower.index
end

function Navigation:GetLastRouteMetrics()
	return self._lastRouteMetrics and table.clone(self._lastRouteMetrics)
end

function Navigation:ClearDebugPath()
	if self._debugFolder then
		self._debugFolder:Destroy()
		self._debugFolder = nil
	end
end

function Navigation:DrawDebugPath(points)
	self:ClearDebugPath()
	if not Config.DebugPath then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "JoeNavigationPath"
	for _, point in points do
		local part = Instance.new("Part")
		part.Name = "Waypoint"
		part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
		part.Shape, part.Size, part.Position = Enum.PartType.Ball, Vector3.one * 0.5, point.Position
		part.Color = if point.Action == Enum.PathWaypointAction.Jump
			then Color3.fromRGB(255, 130, 30)
			else Color3.fromRGB(0, 220, 255)
		part.Parent = folder
	end
	folder.Parent, self._debugFolder = Workspace, folder
end

function Navigation:ComputePathWithCost(goal)
	if not Math.IsFiniteVector3(goal) then
		return nil, nil, "noPath"
	end
	local token = self._token
	local function owns()
		return self:IsTokenActive(token)
	end
	if not owns() then
		return nil, nil, "cancelled"
	end
	local key = string.format("%.1f:%.1f:%.1f", goal.X, goal.Y, goal.Z)
	local cached = self._preview[key]
	if
		cached
		and os.clock() - cached.at < 1
		and (self._rootPart.Position - cached.origin).Magnitude < 2
	then
		local points = table.clone(cached.points)
		self._prepared[points] = cached.metadata
		return points, cached.cost, "arrived"
	end
	local plan, reason = self._planner:Compute(goal, nil, owns, { direct = true })
	if not owns() then
		self._planner:Release(plan)
		return nil, nil, "cancelled"
	end
	if not plan then
		return nil, nil, reason == "cancelled" and "cancelled" or "noPath"
	end
	self:Capture(plan)
	local points, cost = table.clone(plan.waypoints), plan.metrics.routeDistance
	local metadata = {
		origin = plan.origin,
		resolvedGoal = plan.resolvedGoal,
		isDirect = plan.isDirect,
		isVault = plan.isVault,
		isContinuation = plan.isContinuation,
		takeoffRadius = plan.takeoffRadius,
		takeoffHold = plan.takeoffHold,
		jumpScale = plan.jumpScale,
	}
	self._prepared[points] = metadata
	local count = 0
	for entryKey, entry in self._preview do
		if os.clock() - entry.at > 1 then
			self._preview[entryKey] = nil
		else
			count += 1
		end
	end
	if count >= 24 then
		table.clear(self._preview)
	end
	self._preview[key] =
		{ points = points, cost = cost, origin = plan.origin, at = os.clock(), metadata = metadata }
	self._planner:Release(plan)
	return points, cost, "arrived"
end

function Navigation:ComputePath(goal)
	local points = self:ComputePathWithCost(goal)
	return points
end

function Navigation:FollowPath(goal, token, isActive, serverLagging, progress, prepared)
	return RouteRunner.Run(self, function()
		return goal
	end, token, isActive, serverLagging, progress, {}, prepared)
end

function Navigation:FollowTarget(getGoal, token, isActive, serverLagging, options, progress)
	local settings = table.clone(options or {})
	settings.moving = true
	return RouteRunner.Run(self, getGoal, token, isActive, serverLagging, progress, settings)
end

function Navigation:Destroy()
	if self._destroyed then
		return
	end
	self:Cancel()
	self._destroyed = true
	self._planner:Destroy()
	table.clear(self._preview)
	table.clear(self._prepared)
end

return Navigation
