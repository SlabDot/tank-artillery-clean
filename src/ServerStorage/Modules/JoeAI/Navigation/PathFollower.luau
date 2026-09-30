--!nonstrict
--!optimize 2

local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Parent.Config)
local Math = require(script.Parent.RouteMath)

local Follower = {}
Follower.__index = Follower

function Follower.new(humanoid, root, planner)
	return setmetatable({
		humanoid = humanoid,
		root = root,
		planner = planner,
		clearance = Math.RootClearance(humanoid, root),
		plan = nil,
		connections = {},
		blockedByIndex = {},
		lastJump = -math.huge,
	}, Follower)
end

function Follower:Airborne()
	local state = self.humanoid:GetState()
	return self.humanoid.FloorMaterial == Enum.Material.Air
		or state == Enum.HumanoidStateType.Jumping
		or state == Enum.HumanoidStateType.Freefall
end

function Follower:HasSupport()
	local root, humanoid = self.root, self.humanoid
	local character = root.Parent
	if not character then
		return false
	end
	local clearance = Math.RootClearance(humanoid, root)
	local params = self.supportParams
	if not params then
		params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { character }
		params.RespectCanCollide = true
		params.IgnoreWater = true
		self.supportParams = params
	end
	params.CollisionGroup = root.CollisionGroup
	local radius = math.min(root.Size.X * 0.4, 0.8)
	for _, offset in
		{
			Vector3.zero,
			Vector3.xAxis * radius,
			-Vector3.xAxis * radius,
			Vector3.zAxis * radius,
			-Vector3.zAxis * radius,
		}
	do
		local hit =
			Workspace:Raycast(root.Position + offset, -Vector3.yAxis * (clearance + 0.4), params)
		if hit and hit.Normal.Y >= 0.5 then
			return true
		end
	end
	return false
end

function Follower:Locked()
	local now = os.clock()
	if not self:Airborne() then
		self.airborneSince = nil
		return now - self.lastJump < 0.15
	end
	self.airborneSince = self.airborneSince or now
	-- A stationary body supported on a ledge must not wait forever for FloorMaterial.
	if
		now - self.airborneSince >= 0.65
		and now - self.lastJump >= 0.65
		and self.root.AssemblyLinearVelocity.Magnitude < 1.5
	then
		if now >= (self.nextSupportCheck or 0) then
			self.nextSupportCheck = now + 0.15
			self.supported = self:HasSupport()
		end
		if self.supported then
			return false
		end
	end
	return true
end

function Follower:Clear(stop)
	for _, connection in self.connections do
		connection:Disconnect()
	end
	table.clear(self.connections)
	self.plan = nil
	self.blocked, self.blockedAt = nil, nil
	table.clear(self.blockedByIndex)
	self.recoveryDirection = nil
	self.flightActive = false
	self.landingReached = nil
	self.liftUntil = nil
	if stop then
		self.heading = nil
		if self.root.Parent then
			self.humanoid:Move(Vector3.zero, false)
		end
	end
end

-- Eases the move direction toward the new heading instead of snapping at every waypoint and
-- repath. Sharp turns and jumps take the new heading at once: easing those would carry Joe
-- wide into a door frame or off a ledge.
function Follower:SmoothHeading(movement, dt, walking)
	local previous = self.heading
	if not walking or self.flightActive or movement.Magnitude < 0.01 or not previous
		or previous:Dot(movement) < Config.PathTurnSmoothingMinimumDot then
		self.heading = if movement.Magnitude > 0.01 then movement else nil
		return movement
	end
	local alpha = 1 - math.exp(-Config.PathTurnResponse * dt)
	local blended = previous:Lerp(movement, alpha)
	local heading = if blended.Magnitude > 0.01 then blended.Unit else movement
	self.heading = heading
	return heading
end

function Follower:RefreshBlocked()
	self.blocked, self.blockedAt = nil, nil
	for at, blockedAt in self.blockedByIndex do
		if at < self.index then
			self.blockedByIndex[at] = nil
		elseif not self.blocked or at < self.blocked then
			self.blocked, self.blockedAt = at, blockedAt
		end
	end
end

function Follower:SetPlan(plan, index)
	self:Clear(false)
	self.plan, self.index = plan, index
	self.blocked, self.blockedAt, self.jumpedIndex = nil, nil, nil
	self.pointStarted = os.clock()
	self.pointOrigin = self.root.Position
	self.pointTarget, self.bestDistance = nil, math.huge
	self.lastProgress = os.clock()
	if plan.path then
		table.insert(
			self.connections,
			plan.path.Blocked:Connect(function(at)
				if self.plan == plan and at >= self.index then
					-- Preserve the nearest obstruction and its original confirmation time.
					self.blockedByIndex[at] = self.blockedByIndex[at] or os.clock()
					self:RefreshBlocked()
				end
			end)
		)
		table.insert(
			self.connections,
			plan.path.Unblocked:Connect(function(at)
				if self.plan == plan then
					self.blockedByIndex[at] = nil
					self:RefreshBlocked()
				end
			end)
		)
	end
end

function Follower:Jump(direction, recovery)
	if self:Locked() or not self.humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping) then
		return false
	end
	self.lastJump = os.clock()
	self.liftUntil = self.plan and self.plan.takeoffHold and (self.lastJump + self.plan.takeoffHold)
	self.flightActive = true
	self.recoveryDirection = recovery and direction or nil
	self.humanoid:Move(direction, false)
	self.humanoid.Jump = true
	self.humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
	self.lastProgress = os.clock()
	return true
end

function Follower:Update(dt, lagging, progress, owns)
	local plan = self.plan
	if not plan then
		return "empty"
	end
	if not owns() then
		return "cancelled"
	end
	local now = os.clock()
	if self.flightActive and not self:Locked() then
		self.flightActive = false
	end
	if self.recoveryDirection then
		if self:Locked() then
			self.humanoid:Move(self.recoveryDirection, false)
			return "running"
		end
		self.recoveryDirection = nil
		return "recovered"
	end
	local points = plan.waypoints
	for _ = 1, 12 do
		local point = points[self.index]
		if not point then
			return "arrived"
		end
		if progress then
			local ok, allowed = pcall(progress, point.Position, self.index)
			if not ok or allowed ~= true then
				return "cancelled"
			end
		end
		if not owns() then
			return "cancelled"
		end
		local offset = Math.Horizontal(point.Position - self.root.Position)
		local distance = offset.Magnitude
		local following = points[self.index + 1]
		local radius = if following then 0.75 else 1.25
		if following and point.Action == Enum.PathWaypointAction.Walk
			and following.Action == Enum.PathWaypointAction.Walk then
			-- Cutting toward the next point early is what keeps corners from looking robotic;
			-- the WalkBetween check below still refuses any cut that would clip a wall.
			radius = Config.PathWaypointPassRadius
		end
		local takeoff = plan.isVault
			and following
			and following.Action == Enum.PathWaypointAction.Jump
		if takeoff then
			radius = plan.takeoffRadius or 0.2
		end
		local air = self:Airborne()
		local reached = distance <= radius
		if following and not reached and not takeoff then
			local direction = Math.HorizontalUnit(point.Position - self.pointOrigin)
			if direction then
				local beyond = Math.Horizontal(self.root.Position - point.Position)
				local along = beyond:Dot(direction)
				reached = along >= 0
					and (beyond - direction * along).Magnitude <= 1.2
					and distance < math.max(2, self.humanoid.WalkSpeed * dt * 2)
			end
		end
		-- Waypoints are floor positions, not HumanoidRootPart positions.
		local footY = self.root.Position.Y - self.clearance
		local verticalOK = math.abs(footY - point.Position.Y) <= Config.PathStepHeight
			or (air and self.flightActive and footY >= point.Position.Y - Config.PathStepHeight)
		if reached and verticalOK and following and not takeoff
			and point.Action == Enum.PathWaypointAction.Walk
			and following.Action == Enum.PathWaypointAction.Walk
			and self.planner and not self:Locked() then
			-- Arrival tolerance must not turn a safe polyline into a diagonal through a wall.
			if not self.planner:WalkBetween(self.root.Position, following.Position, false) then
				if distance <= 0.15 then
					return "blocked"
				end
				reached = false
			end
		end
		if point.Action == Enum.PathWaypointAction.Jump and self.jumpedIndex ~= self.index then
			-- Jump describes the traversal to this point; it may be on top of a ledge.
			-- Waiting to stand at that point before jumping deadlocks below the ledge.
			if not self:Locked() then
				local direction = Math.HorizontalUnit(offset)
				if distance < 0.8 and following then
					direction = Math.HorizontalUnit(following.Position - self.root.Position)
				end
				if direction and self:Jump(direction, false) then
					self.jumpedIndex = self.index
				end
			elseif air and self.flightActive then
				self.jumpedIndex = self.index
			end
		end
		if self.liftUntil and now < self.liftUntil then
			self.humanoid:Move(Vector3.zero, false)
			return "running"
		end
		local actionReady = point.Action ~= Enum.PathWaypointAction.Jump
			or self.jumpedIndex == self.index
		local landingPending = plan.isVault
			and point.Action == Enum.PathWaypointAction.Jump
			and self:Locked()
		-- Do not reverse in midair to chase a landing point already crossed.
		if landingPending and reached then
			self.landingReached = self.index
		end
		if self.landingReached == self.index then
			if self:Locked() then
				self.humanoid:Move(Vector3.zero, false)
				return "running"
			end
			reached = distance <= 3
			self.landingReached = nil
		end
		if
			reached
			and verticalOK
			and actionReady
			and not landingPending
			and (following or not self:Locked())
		then
			self.index += 1
			self:RefreshBlocked()
			self.pointOrigin = point.Position
			self.pointStarted, self.lastProgress, self.bestDistance = now, now, math.huge
			continue
		end
		if self.pointTarget ~= point.Position then
			-- Direct routes retarget this waypoint while it is being followed.
			self.pointTarget, self.bestDistance = point.Position, math.huge
		end
		local movement = if distance > 0.01 then offset / distance else Vector3.zero
		if distance + 0.15 < self.bestDistance then
			self.bestDistance, self.lastProgress = distance, now
		elseif
			Math.Horizontal(self.root.AssemblyLinearVelocity):Dot(movement)
			>= Config.PathLowSpeedThreshold
		then
			-- Running at speed toward a goal that keeps its distance is not a stall.
			self.lastProgress = now
		end
		if lagging then
			self.lastProgress += math.min(dt, 0.2)
			self.pointStarted += math.min(dt, 0.2)
		end
		local fraction =
			math.min(1, distance / math.max(self.humanoid.WalkSpeed * math.max(dt, 1 / 120), 0.1))
		local jumpScale = (self.flightActive and plan.jumpScale) or 1
		movement = self:SmoothHeading(movement, dt, point.Action == Enum.PathWaypointAction.Walk)
		self.humanoid:Move(movement * fraction * jumpScale, false)
		if not self:Locked() then
			if now - self.lastProgress > 1.1 then
				return "stuck"
			end
			local timeout = math.max(
				3,
				(point.Position - self.pointOrigin).Magnitude
						/ math.max(self.humanoid.WalkSpeed, 1)
						* 3
					+ 1
			)
			if now - self.pointStarted > timeout then
				return "stuck"
			end
			if self.blocked and self.blocked >= self.index and self.blocked <= self.index + 1
				and now - (self.blockedAt or now) >= Config.PathBlockedConfirmationDuration then
				local nextPoint = points[math.min(self.blocked, #points)]
				if not self.planner or not nextPoint
					or not self.planner:WalkBetween(self.root.Position, nextPoint.Position, false) then
					return "blocked"
				end
			end
		end
		return "running", movement
	end
	return "running"
end

function Follower:Destroy()
	self:Clear(true)
end

return Follower
