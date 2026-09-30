--!nonstrict
--!optimize 2

local PathfindingService = game:GetService("PathfindingService")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Parent.Config)
local Math = require(script.Parent.RouteMath)
local World = require(script.Parent.NavigationWorld)
local Detour = require(script.Parent.DetourPlanner)
local Traversal = require(script.Parent.PlannerTraversal)
local Jumps = require(script.Parent.PlannerJumps)

local Planner = {}
Planner.__index = Planner

for name, method in Traversal do
	Planner[name] = method
end
for name, method in Jumps do
	Planner[name] = method
end

local active = Math.IsActive

function Planner.new(character, humanoid, root)
	local torso = character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso") or root
	local width = math.max(root.Size.X, root.Size.Z, torso.Size.X, torso.Size.Z) + 0.2
	local clearance = math.max(Math.RootClearance(humanoid, root), 1)
	local height = Config.AgentParameters.AgentHeight
	local step = math.clamp(Config.PathStepHeight, 0.5, clearance)
	-- Walking probes span from the step-up height to head height: the humanoid
	-- climbs anything lower, so only geometry above it can block a walk.
	local probeHeight = math.max(1, height - step)
	return setmetatable({
		character = character,
		humanoid = humanoid,
		root = root,
		clearance = clearance,
		width = width,
		step = step,
		body = Vector3.new(width, math.max(1, math.min(height - 1, clearance * 2 - 0.5)), width),
		probe = Vector3.new(Config.PathProbeWidth, probeHeight, Config.PathProbeWidth),
		corridor = Vector3.new(Config.PathCorridorWidth, probeHeight, Config.PathCorridorWidth),
		probeLift = Vector3.yAxis * (step + probeHeight * 0.5 - clearance),
		world = World.CreateAgent(character, root.CollisionGroup),
		filtersAt = 0,
		busy = nil,
		destroyed = false,
	}, Planner)
end

function Planner:MakePlan(path, points, origin, requested, goal, direct)
	return {
		path = path,
		waypoints = points,
		origin = origin,
		requestedGoal = requested,
		resolvedGoal = goal,
		isDirect = direct == true,
		isFallback = Math.HorizontalDistance(goal, requested) > 0.5,
		isPartial = false,
		entryIndex = 1,
		metrics = Math.Measure(points, origin, requested, goal),
	}
end

function Planner:Native(origin, goal, check, wide)
	local waitUntil = os.clock() + 3
	while self.busy do
		if self.destroyed or not active(check) then
			return nil, "cancelled"
		end
		if os.clock() > waitUntil then
			return nil, "busy"
		end
		task.wait(0.03)
	end
	if self.destroyed or not active(check) then
		return nil, "cancelled"
	end
	local params = table.clone(Config.AgentParameters)
	params.Costs = table.clone(Config.AgentParameters.Costs)
	params.AgentRadius = math.max(params.AgentRadius, self.width * 0.5) + (wide and 0.25 or 0)
	params.AgentHeight = math.ceil(params.AgentHeight)
	params.WaypointSpacing = 3
	local created, path = pcall(PathfindingService.CreatePath, PathfindingService, params)
	if not created then
		return nil, "error"
	end
	local job = { done = false, abandoned = false, path = path }
	self.busy = job
	task.spawn(function()
		job.ok = pcall(path.ComputeAsync, path, origin, goal)
		job.done = true
		if self.busy == job then
			self.busy = nil
		end
		if job.abandoned then
			path:Destroy()
		end
	end)
	local deadline = os.clock() + 3
	while not job.done do
		if self.destroyed or not active(check) or os.clock() >= deadline then
			if job.done then
				path:Destroy()
			else
				job.abandoned = true
			end
			return nil, if self.destroyed or not active(check) then "cancelled" else "busy"
		end
		task.wait(0.03)
	end
	if self.destroyed or not active(check) then
		path:Destroy()
		return nil, "cancelled"
	end
	if not job.ok or path.Status ~= Enum.PathStatus.Success then
		path:Destroy()
		return nil, "noPath"
	end
	local ok, points = pcall(path.GetWaypoints, path)
	if not ok or #points < 1 then
		path:Destroy()
		return nil, "noPath"
	end
	-- Voxel navmesh heights can lie inside sloped collision geometry.
	-- Project each point onto nearby physical support while preserving indexes/actions.
	local ray = self:Filters()
	for index, point in points do
		local hit = Workspace:Raycast(point.Position + Vector3.yAxis * 4.5, -Vector3.yAxis * 9, ray)
		if hit and hit.Normal.Y >= 0.3 and math.abs(hit.Position.Y - point.Position.Y) <= 4 then
			points[index] = PathWaypoint.new(hit.Position, point.Action, point.Label)
		end
	end
	-- Validate walking segments before moving. Thin fences can be absent from
	-- the voxel map; discovering them only at contact causes stops and U-turns.
	local previous = origin
	for index, point in points do
		if not active(check) then
			path:Destroy()
			return nil, "cancelled"
		end
		if point.Action == Enum.PathWaypointAction.Walk and not self:WalkBetween(previous, point.Position, false) then
			local following = points[index + 1]
			local sidestep = self:Sidestep(
				previous,
				point.Position,
				following and following.Action == Enum.PathWaypointAction.Walk and following.Position or nil
			)
			if not sidestep then
				path:Destroy()
				return nil, "noPath"
			end
			points[index] = PathWaypoint.new(sidestep, point.Action, point.Label)
		end
		previous = points[index].Position
		if index % 16 == 0 then
			task.wait()
		end
	end
	return { path = path, points = points }, "success"
end

-- Search physical corridors when the voxel route crosses blocking geometry.
function Planner:WalkingDetour(requested, goal, check)
	local origin = self.root.Position
	local start, finish = self:Center(origin), self:Center(goal)
	if not start or not finish then
		return nil
	end
	local ray = self:Filters()
	local points, result = Detour.Compute({
		origin = start,
		goal = finish,
		probe = { Clearance = self.clearance, Context = { Raycast = ray } },
		shouldContinue = check,
		canWalk = function(from, target)
			return self:WalkBetween(from, target, true)
		end,
		canJump = function()
			return false
		end,
	})
	if not points or #points == 0 or not active(check) then
		return nil
	end
	local resolved = points[#points].Position
	local plan = self:MakePlan(nil, points, origin, requested, resolved, false)
	plan.isContinuation = result == "partial"
	return plan
end

function Planner:Compute(goal, alternate, check, options)
	options = options or {}
	if self.destroyed or not active(check) then
		return nil, "cancelled"
	end
	if not Math.IsFiniteVector3(goal) then
		return nil, "noPath"
	end
	local origin = self.root.Position
	local requested = self:Ground(goal) or goal
	local goals = { requested }
	if Math.IsFiniteVector3(alternate) then
		local ground = self:Ground(alternate)
		if ground and (ground - requested).Magnitude > 0.5 then
			table.insert(goals, ground)
		end
	end
	local reason = "noPath"
	for _, target in goals do
		if options.direct and not options.recovery and self:WalkBetween(origin, target, true, true) then
			return self:MakePlan(
				nil,
				{ PathWaypoint.new(target, Enum.PathWaypointAction.Walk) },
				origin,
				requested,
				target,
				true
			),
				"success"
		end
		-- A physical rejection must not select the same navmesh corridor again.
		-- Thin obstacles can be absent from the voxel map despite blocking the body.
		if options.recovery then
			local vault = self:VaultPlan(origin, requested, target)
			if vault then
				return vault, "success"
			end
			local detour = self:WalkingDetour(requested, target, check)
			if detour then
				return detour, "success"
			end
			if not active(check) then
				return nil, "cancelled"
			end
		end
		local native
		native, reason = self:Native(origin, target + Vector3.yAxis * self.clearance, check, options.recovery)
		if native then
			return self:MakePlan(native.path, native.points, origin, requested, target, false), "success"
		end
		if reason ~= "noPath" then
			return nil, reason
		end
		-- Prefer the navmesh route (including stairs) before a custom vault.
		local vault = self:VaultPlan(origin, requested, target)
		if vault then
			return vault, "success"
		end
		local detour = self:WalkingDetour(requested, target, check)
		if detour then
			return detour, "success"
		end
	end
	if options.recovery then
		local native
		native, reason = self:Native(origin, requested + Vector3.yAxis * self.clearance, check, false)
		if native then
			return self:MakePlan(native.path, native.points, origin, requested, requested, false), "success"
		end
		if reason ~= "noPath" then
			return nil, reason
		end
	end
	if options.adjustGoal then
		local candidates = {}
		for i = 0, 7 do
			local angle = i * math.pi / 4
			local target = self:Ground(requested + Vector3.new(math.cos(angle), 0, math.sin(angle)) * 3)
			if target and math.abs(target.Y - requested.Y) < 2 and self:WalkBetween(requested, target, true) then
				table.insert(candidates, target)
			end
		end
		table.sort(candidates, function(a, b)
			return (a - origin).Magnitude < (b - origin).Magnitude
		end)
		for i = 1, math.min(3, #candidates) do
			local target = candidates[i]
			local native
			native, reason = self:Native(origin, target + Vector3.yAxis * self.clearance, check, false)
			if native then
				return self:MakePlan(native.path, native.points, origin, requested, target, false), "success"
			end
			if reason ~= "noPath" then
				return nil, reason
			end
		end
	end
	return nil, reason
end

function Planner:Entry(plan)
	local points, origin = plan.waypoints, self.root.Position
	if #points == 0 then
		return nil
	end
	if plan.isDirect then
		return self:WalkBetween(origin, plan.resolvedGoal, true, true) and 1 or nil
	end
	if plan.isVault and (origin - plan.origin).Magnitude <= 2 then
		if
			#points > 1
			and points[1].Action == Enum.PathWaypointAction.Walk
			and Math.HorizontalDistance(origin, points[1].Position) < 0.2
		then
			return 2
		end
		return 1
	end
	-- Join the segment ahead of the current position; never skip a required jump.
	local limit = #points
	for i, point in points do
		if point.Action == Enum.PathWaypointAction.Jump then
			limit = i - 1
			break
		end
	end
	if limit == 0 then
		-- Some native paths begin with a jump at the start position.
		return (origin - plan.origin).Magnitude <= 2 and 1 or nil
	end
	local nearest, distance = nil, math.huge
	for i = 1, limit do
		local point = points[i]
		local d = Math.HorizontalDistance(origin, point.Position)
		if
			d < distance
			and math.abs(origin.Y - self.clearance - point.Position.Y) <= 2
			and self:WalkBetween(origin, point.Position, false)
		then
			nearest, distance = i, d
		end
	end
	if not nearest then
		return nil
	end
	local entry = nearest
	for i = nearest + 1, math.min(limit, nearest + 3) do
		local previous, point = points[i - 1].Position, points[i].Position
		local segment = Math.HorizontalUnit(point - previous)
		if not segment or Math.Horizontal(origin - previous):Dot(segment) < -0.25 then
			break
		end
		if
			Math.HorizontalDistance(origin, point) > 12
			or not self:WalkBetween(origin, point, false, true)
		then
			break
		end
		entry = i
	end
	return entry
end

function Planner:Continuation(goal, preferred)
	local origin = self.root.Position
	local heading, distance = Math.HorizontalUnit(goal - origin)
	if not heading or distance < 1.5 then
		return nil
	end
	local step = math.min(distance, math.clamp(self.humanoid.WalkSpeed * 0.3, 2, 5))
	-- While planning, only continue an established heading on the same level.
	-- Guessing a new direction toward an elevated/occluded goal caused detours
	-- followed by a U-turn as soon as the real route arrived.
	local ground = self:Ground(goal)
	if not ground or math.abs(ground.Y - (origin.Y - self.clearance)) > 1.5 then
		return nil
	end
	local previous = preferred and Math.HorizontalUnit(preferred)
	if not previous or previous:Dot(heading) <= 0.2 then
		return nil
	end
	local destination = self:Ground(origin + previous * step)
	if not destination or not self:WalkBetween(origin, destination, true, true) then
		return nil
	end
	local plan = self:MakePlan(
		nil,
		{ PathWaypoint.new(destination, Enum.PathWaypointAction.Walk) },
		origin,
		goal,
		destination,
		false
	)
	plan.isContinuation = true
	return plan
end

function Planner:RemainingDistance(plan, index, destination)
	local previous = self.root.Position
	local distance = 0
	for i = index, #plan.waypoints do
		local point = plan.waypoints[i].Position
		distance += Math.HorizontalDistance(previous, point)
		previous = point
	end
	if destination then
		distance += Math.HorizontalDistance(previous, destination)
	end
	return distance
end

function Planner:Release(plan)
	if plan and plan.path then
		plan.path:Destroy()
		plan.path = nil
	end
end

function Planner:Destroy()
	self.destroyed = true
	if self.overlapProbe then
		self.overlapProbe:Destroy()
		self.overlapProbe = nil
	end
	self.world:Destroy()
end

return Planner
