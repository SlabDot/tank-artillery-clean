--!nonstrict
--!optimize 2

local RunService = game:GetService("RunService")

local Config = require(script.Parent.Parent.Config)
local Diagnostics = require(script.Parent.Parent.Diagnostics)
local Math = require(script.Parent.RouteMath)

local RouteRunner = {}

local check = Math.IsActive

local function position(getter)
	if not getter then
		return nil
	end
	local ok, result = pcall(getter)
	return ok and Math.IsFiniteVector3(result) and result or nil
end

-- Keep a useful corridor until a different direction is necessary or consistently better.
local function shouldReplaceRoute(self, route, candidate, entry, goal, now, choice, stalled, moving)
	local follower = self._follower
	local oldPoint = route and route.waypoints[follower.index]
	if not oldPoint or route.isContinuation then
		choice.changedAt, choice.pendingDirection = now, nil
		return true
	end
	local origin = self._rootPart.Position
	local oldDirection = Math.HorizontalUnit(oldPoint.Position - origin)
	local newDirection = Math.HorizontalUnit(candidate.waypoints[entry].Position - origin)
	local blocked = follower.blocked and follower.blocked <= follower.index + 1
	if stalled or blocked or not oldDirection or not newDirection then
		choice.changedAt, choice.pendingDirection = now, nil
		return true
	end
	if oldDirection:Dot(newDirection) >= 0.35 then
		choice.pendingDirection = nil
		return true
	end
	local remaining = self._planner:RemainingDistance(route, follower.index)
	if remaining <= 2 then
		choice.changedAt, choice.pendingDirection = now, nil
		return true
	end
	local oldCost = self._planner:RemainingDistance(route, follower.index, goal)
	local newCost = self._planner:RemainingDistance(candidate, entry, goal)
	local improved = oldCost - newCost >= math.max(6, oldCost * 0.2)
	if not choice.pendingDirection or choice.pendingDirection:Dot(newDirection) < 0.8 then
		choice.pendingDirection, choice.pendingSince = newDirection, now
	end
	local goalMoved = Math.HorizontalDistance(goal, route.resolvedGoal) >= 4
	-- A moving target that went another way is not corridor oscillation:
	-- holding the stale route makes the chaser overshoot, then turn back.
	if moving and (improved or (goalMoved and newCost <= oldCost + 2)) then
		choice.changedAt, choice.pendingDirection = now, nil
		return true
	end
	local stable = goalMoved
		and now - choice.pendingSince >= 0.6
		and newCost <= oldCost + math.max(4, oldCost * 0.1)
	local held = now - choice.changedAt >= 0.8
	if held and (improved or stable) then
		choice.changedAt, choice.pendingDirection = now, nil
		return true
	end
	return false
end

function RouteRunner.Run(self, getGoal, token, isActive, serverLagging, progress, options, prepared)
	options = options or {}
	local moving = options.moving == true
	local interval = Math.SafeNumber(options.replanInterval, 0.4, 0.25, 5)
	local drift = Math.SafeNumber(options.replanDistance, 4, 1, 40)
	local limit = Math.SafeNumber(options.maxFailures, moving and 6 or 4, 1, 20)
	local closed, pending, ready, route = false, false, nil, nil
	local nextRequest, failures, recoveries, attempts = 0, 0, 0, 0
	local lastMovement, anchor = os.clock(), self._rootPart.Position
	local lastRequestGoal, lastDirect, nextJump, nextState = nil, 0, 0, 0
	local waitingSince = os.clock()
	local recoveryAnchor = self._rootPart.Position
	local nextContinuation, nextEscape = 0, 0
	local previousMovement = self._humanoid.MoveDirection
	local choice = { changedAt = -math.huge, pendingSince = 0, pendingDirection = nil }
	local function owns()
		return not closed and self:IsTokenActive(token)
	end
	local function running()
		local allowed = owns() and check(isActive)
		return allowed and owns()
	end
	local function dropRoute(stop)
		if self._token == token then
			self._follower:Clear(stop)
		end
		self._planner:Release(route)
		route = nil
	end
	local function finish(success, result)
		closed = true
		if self._token == token then
			self._follower:Clear(true)
			self:State(result)
			self:ClearDebugPath()
		end
		self._planner:Release(route)
		self._planner:Release(ready)
		Diagnostics.Record("navigationResult", {
			success = success,
			result = result,
			attempts = attempts,
			failures = failures,
			recoveries = recoveries,
		})
		return success, result
	end
	local function request(goal)
		if pending or ready or not owns() or os.clock() < nextRequest then
			return
		end
		pending, nextRequest = true, os.clock() + interval
		attempts += 1
		lastRequestGoal = goal
		local alternate = position(options.getAlternatePosition)
		local recovery = recoveries > 0
		task.spawn(function()
			local ok, plan, reason =
				pcall(self._planner.Compute, self._planner, goal, alternate, owns, {
					direct = not recovery,
					recovery = recovery,
					adjustGoal = moving,
				})
			if not owns() then
				if ok then
					self._planner:Release(plan)
				end
				pending = false
				return
			end
			if ok and plan then
				ready = plan
			else
				if not route and reason ~= "busy" then
					failures += 1
				end
				nextRequest = os.clock() + math.min(0.15 * 2 ^ math.min(failures, 3), 1)
				self._rootPart:SetAttribute(
					"NavigationFailure",
					ok and tostring(reason) or tostring(plan)
				)
			end
			pending = false
		end)
	end
	-- Keep moving while a replacement computes: walk straight to the goal when
	-- the corridor is clear, otherwise continue the established heading.
	local function bridge(goal)
		if not owns() then
			return false
		end
		local planner = self._planner
		local plan
		if self:CanTraverseBetween(self._rootPart.Position, goal, true, true) then
			local ground = planner:Ground(goal) or goal
			plan = planner:MakePlan(
				nil,
				{ PathWaypoint.new(ground, Enum.PathWaypointAction.Walk) },
				self._rootPart.Position,
				goal,
				ground,
				true
			)
		else
			plan = planner:Continuation(goal, previousMovement)
		end
		if not plan then
			return false
		end
		route = plan
		self._follower:SetPlan(route, 1)
		self:Capture(route)
		return true
	end
	if prepared and #prepared > 0 then
		local goal = position(getGoal)
		if goal then
			local direct = #prepared == 1 and prepared[1].Action == Enum.PathWaypointAction.Walk
			local metadata = self._prepared[prepared]
			ready = self._planner:MakePlan(
				nil,
				table.clone(prepared),
				metadata and metadata.origin or self._rootPart.Position,
				goal,
				metadata and metadata.resolvedGoal or goal,
				metadata and metadata.isDirect or direct
			)
			if metadata then
				ready.isVault, ready.takeoffRadius = metadata.isVault, metadata.takeoffRadius
				ready.isContinuation = metadata.isContinuation
				ready.takeoffHold, ready.jumpScale = metadata.takeoffHold, metadata.jumpScale
			end
		end
	end
	local dt = 1 / 60
	while running() do
		local now = os.clock()
		local goal = position(getGoal)
		if not owns() then
			return finish(false, "cancelled")
		end
		if not goal then
			return finish(false, "cancelled")
		end
		local follower = self._follower
		local locked = follower:Locked()
		if Math.HorizontalDistance(self._rootPart.Position, anchor) > 0.5 then
			anchor, lastMovement = self._rootPart.Position, now
			waitingSince = now
		end
		local nextPoint = route and route.waypoints[follower.index]
		local approachingJump = nextPoint
			and (nextPoint.Action == Enum.PathWaypointAction.Jump or (route.isVault and follower.index <= 2))
			and now - lastMovement < 0.8
		if ready and not locked and not approachingJump then
			local candidate = ready
			ready = nil
			local entry = self._planner:Entry(candidate)
			if entry then
				local accept = shouldReplaceRoute(
					self,
					route,
					candidate,
					entry,
					goal,
					now,
					choice,
					now - lastMovement >= 0.8,
					moving
				)
				if accept then
					local previous = route
					route = candidate
					route.entryIndex = entry
					follower:SetPlan(route, entry)
					self._planner:Release(previous)
					self:Capture(route)
					self._rootPart:SetAttribute("NavigationFailure", nil)
				else
					self._planner:Release(candidate)
				end
			else
				self._planner:Release(candidate)
				if not route then
					failures += 1
				end
				nextRequest = now + 0.1
			end
		end
		if not route and not locked then
			request(goal)
			if not ready and now >= nextContinuation then
				nextContinuation = now + 0.15
				local continuation = self._planner:Continuation(goal, previousMovement)
				if continuation then
					route = continuation
					follower:SetPlan(route, 1)
				end
			end
		end
		if not route then
			if failures >= limit or now - waitingSince > 12 then
				return finish(false, recoveries > 0 and "stuck" or "noPath")
			end
			self:State(locked and "waitingForGround" or "planning", goal)
		else
			if route.isDirect and now >= lastDirect and not locked then
				lastDirect = now + 0.12
				local destination = moving and goal or route.resolvedGoal
				if self:CanTraverseBetween(self._rootPart.Position, destination, true, true) then
					local ground = self._planner:Ground(destination) or destination
					route.resolvedGoal = ground
					route.waypoints[1] = PathWaypoint.new(ground, Enum.PathWaypointAction.Walk)
				else
					-- Continue toward the previous safe endpoint while a new route is built.
					-- If that segment is also obstructed, do not keep pushing into it.
					if
						not self:CanTraverseBetween(
							self._rootPart.Position,
							route.resolvedGoal,
							true,
							true
						)
					then
						dropRoute(false)
						nextRequest = now
						request(goal)
						if not bridge(goal) then
							self._follower:Clear(true)
						end
						dt = math.clamp(RunService.Heartbeat:Wait(), 1 / 240, 0.25)
						continue
					end
					request(goal)
				end
			end
			if follower.blocked and follower.blocked >= follower.index and not locked then
				request(goal)
			end
			local lagging = serverLagging and check(serverLagging) or false
			if not running() then
				return finish(false, "cancelled")
			end
			local status, direction = follower:Update(dt, lagging, progress, owns)
			if direction and direction.Magnitude > 0.1 then
				previousMovement = direction
			end
			if not owns() then
				return finish(false, "cancelled")
			end
			if status == "cancelled" then
				return finish(false, "cancelled")
			end
			if now >= nextState then
				self:State(locked and "jumping" or "following", goal, follower.index)
				nextState = now + 0.25
			end
			if status == "arrived" then
				local currentGoal = self._planner:Ground(goal) or goal
				local foot = self._rootPart.Position - Vector3.yAxis * self._planner.clearance
				local near = Math.HorizontalDistance(foot, currentGoal)
						<= (moving and 2 or Config.WaypointArrivalRadius)
					and math.abs(foot.Y - currentGoal.Y) <= 1.5
				if
					near and self:CanTraverseBetween(self._rootPart.Position, currentGoal, false)
				then
					return finish(true, "arrived")
				end
				local continuation = route.isContinuation or route.isEscape
				dropRoute(false)
				-- A moving target leaving the old endpoint is normal progress.
				-- Preserve both the completed replacement and an in-flight computation.
				if not moving and not continuation then
					failures += 1
					recoveries += 1
				end
				waitingSince = now
				recoveryAnchor = self._rootPart.Position
				nextRequest = now
				request(goal)
				if not bridge(goal) then
					self._follower:Clear(true)
				end
			elseif status == "recovered" then
				dropRoute(true)
				-- Entry validates the replacement against the landing position.
				nextRequest, failures = now, 0
				request(goal)
			elseif
				status == "stuck"
				or status == "blocked"
				or (not locked and now - lastMovement > 0.9 and not lagging)
			then
				local point = route.waypoints[follower.index]
				local jump = point
					and self._planner:JumpDirection(point.Position - self._rootPart.Position)
				local escape
				if now - lastMovement >= 0.8 and now >= nextEscape then
					nextEscape = now + 1.2
					escape = self._planner:ContactEscape(goal, true)
				end
				if escape then
					dropRoute(false)
					route = escape
					follower:SetPlan(route, 1)
					follower:Update(dt, lagging, progress, owns)
					lastMovement = now
					self._rootPart:SetAttribute("NavigationRecovery", "jumpFromContact")
				elseif jump and now >= nextJump and follower:Jump(jump, true) then
					nextJump, lastMovement = now + 1.2, now
				else
					dropRoute(true)
					-- Keep pending work; discarding it here prolonged every blocked route.
					recoveries += 1
					failures += 1
					recoveryAnchor = self._rootPart.Position
					nextRequest, lastMovement = now, now
					request(goal)
				end
			else
				if not locked and now >= nextJump and direction and route.isDirect then
					local jump = self._planner:JumpDirection(direction)
					if jump and follower:Jump(jump, true) then
						nextJump = now + 1.2
					end
				end
				if
					moving
					and not locked
					and lastRequestGoal
					and (
						Math.HorizontalDistance(goal, lastRequestGoal) >= drift
						or math.abs(goal.Y - lastRequestGoal.Y) >= 3
					)
				then
					request(goal)
				end
				if Math.HorizontalDistance(self._rootPart.Position, recoveryAnchor) > 6 then
					failures, recoveries = 0, 0
					recoveryAnchor = self._rootPart.Position
				end
			end
		end
		dt = math.clamp(RunService.Heartbeat:Wait(), 1 / 240, 0.25)
	end
	return finish(false, "cancelled")
end

return RouteRunner
