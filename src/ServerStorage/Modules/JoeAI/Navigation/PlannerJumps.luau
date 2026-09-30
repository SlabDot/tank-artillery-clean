--!nonstrict
--!optimize 2

local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Parent.Config)
local Math = require(script.Parent.RouteMath)

local WALK = Enum.PathWaypointAction.Walk
local JUMP = Enum.PathWaypointAction.Jump
local VAULT_SPEED_SCALE = 0.92
local VAULT_MARGIN = 0.35
local ESCAPE_ANGLES = {
	0,
	math.pi / 4,
	-math.pi / 4,
	math.pi / 2,
	-math.pi / 2,
	math.pi * 0.75,
	-math.pi * 0.75,
	math.pi,
}

local Jumps = {}

local function canJump(humanoid)
	return Config.AgentParameters.AgentCanJump and humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
end

local function jumpPhysics(humanoid)
	local gravity = math.max(Workspace.Gravity, 1)
	local height = if humanoid.UseJumpPower then humanoid.JumpPower ^ 2 / (2 * gravity) else humanoid.JumpHeight
	return gravity, height
end

local function sweepClear(self, ray, from, samples, pointAt)
	local previous = from
	for i = 1, samples do
		local point = pointAt(i)
		if Workspace:Blockcast(CFrame.new(previous), self.body, point - previous, ray) then
			return false
		end
		previous = point
	end
	return true
end

function Jumps:JumpDirection(wanted)
	local h, root = self.humanoid, self.root
	if not canJump(h) then
		return nil
	end
	local direction = Math.HorizontalUnit(wanted)
	if not direction then
		return nil
	end
	local ray = self:Filters()
	local speed = h.WalkSpeed
	local gravity, height = jumpPhysics(h)
	if speed < 1 or height < 1 then
		return nil
	end
	local duration = 2 * math.sqrt(2 * height / gravity)
	local range = math.min(speed * duration, Config.PathMaximumJumpDistance)
	local hit = Workspace:Blockcast(CFrame.new(root.Position), self.body, direction * math.min(range * 0.5, 5), ray)
	if not hit or hit.Normal.Y > 0.6 then
		return nil
	end
	local candidates = { direction }
	local normal = Math.HorizontalUnit(hit.Normal)
	if normal and (-normal):Dot(direction) > 0.15 then
		table.insert(candidates, -normal)
	end
	for _, heading in candidates do
		local landing = self:Center(root.Position + heading * range)
		if
			not landing
			or math.abs(landing.Y - root.Position.Y) > 1
			or not self:Stand(landing - Vector3.yAxis * self.clearance)
			or self:Forbidden(root.Position, landing)
		then
			continue
		end
		local origin = root.Position
		local clear = sweepClear(self, ray, origin, 10, function(i)
			local t = i / 10
			return origin:Lerp(landing, t) + Vector3.yAxis * (4 * height * t * (1 - t))
		end)
		if clear then
			return heading
		end
	end
	return nil
end

-- A lower floor gives more airtime. Extend the landing instead of slowing
-- down over the obstacle and descending onto its far edge.
local function extendLanding(self, launch, landing, heading, gravity, height)
	if not (launch and landing and landing.Y < launch.Y - 1) then
		return landing
	end
	local speedY = math.sqrt(2 * gravity * height)
	for _ = 1, 2 do
		local flight = (speedY + math.sqrt(speedY ^ 2 + 2 * gravity * (launch.Y - landing.Y))) / gravity
		local reach = math.min(self.humanoid.WalkSpeed * VAULT_SPEED_SCALE * flight, Config.PathMaximumJumpDistance)
		local extended = self:Center(launch + heading * reach)
		if not extended or extended.Y >= launch.Y - 1 then
			break
		end
		landing = extended
	end
	return landing
end

local function vaultWaypoints(self, runup, launch, landing, goal)
	local points = {}
	if runup then
		table.insert(points, PathWaypoint.new(runup - Vector3.yAxis * self.clearance, WALK))
	end
	table.insert(points, PathWaypoint.new(launch - Vector3.yAxis * self.clearance, WALK))
	table.insert(points, PathWaypoint.new(landing - Vector3.yAxis * self.clearance, JUMP))
	table.insert(points, PathWaypoint.new(goal - Vector3.yAxis * self.clearance, WALK))
	return points
end

function Jumps:VaultPlan(origin, requested, goal)
	local a, b = self:Center(origin), self:Center(goal)
	if not a or not b or not self:Stand(goal) then
		return nil
	end
	local direction, distance = Math.HorizontalUnit(b - a)
	if not direction or distance > 128 then
		return nil
	end
	local h = self.humanoid
	if not canJump(h) then
		return nil
	end
	local gravity, height = jumpPhysics(h)
	if height < 1 or h.WalkSpeed < 1 then
		return nil
	end
	local range = math.min(
		h.WalkSpeed * 2 * math.sqrt(2 * height / gravity) * VAULT_SPEED_SCALE,
		Config.PathMaximumJumpDistance
	)
	local launchFraction = if range < 7 then 0.48 else 0.52
	local ray = self:Filters()
	local sweep = a
	if #self:BodyOverlaps(a) > 0 then
		local retreat = self:Center(a - direction * math.max(self.width * 2, 3))
		if not retreat or not self:WalkBetween(a, retreat, true) then
			return nil
		end
		sweep = retreat
	end
	-- Scan at takeoff height; a downward sweep would hit the floor before the fence.
	local hit = Workspace:Blockcast(CFrame.new(sweep), self.body, Math.Horizontal(b - sweep), ray)
	if not hit or math.abs(hit.Normal.Y) > 0.5 then
		return nil
	end
	local normal = Math.HorizontalUnit(-hit.Normal)
	local headings = { direction }
	if normal and normal:Dot(direction) > 0.1 then
		table.insert(headings, 1, normal)
	end
	for _, heading in headings do
		-- Try nearby takeoff positions so the apex clears the full obstacle,
		-- including collision backing behind a decorative fence.
		for _, launchOffset in { 0, -1, 1 } do
			local crossing = Vector3.new(hit.Position.X, a.Y, hit.Position.Z)
			local launch = self:Center(crossing - heading * (range * launchFraction + launchOffset))
			local landing = self:Center(crossing + heading * range * (1 - launchFraction))
			landing = extendLanding(self, launch, landing, heading, gravity, height)
			if
				not launch
				or not landing
				or landing.Y - launch.Y > height - 0.25
				or launch.Y - landing.Y > Config.PathMaximumDropHeight
				or not self:WalkBetween(a, launch, true)
				or not self:WalkCorridor(landing, b)
				or not self:Stand(landing)
				or self:Forbidden(launch, landing)
			then
				continue
			end
			local runup
			local approach = Math.HorizontalUnit(launch - a)
			if approach and approach:Dot(heading) < 0.5 then
				runup = self:Center(launch - heading * math.max(3, h.WalkSpeed * 0.18))
				if not runup or not self:WalkBetween(a, runup, true) or not self:WalkBetween(runup, launch, true) then
					continue
				end
			end
			local launchSpeed = math.sqrt(2 * gravity * height)
			local discriminant = launchSpeed * launchSpeed - 2 * gravity * (landing.Y - launch.Y)
			if discriminant <= 0 then
				continue
			end
			local flight = (launchSpeed + math.sqrt(discriminant)) / gravity
			local horizontalDelta = Math.Horizontal(landing - launch)
			local jumpScale = horizontalDelta.Magnitude / (flight * h.WalkSpeed)
			if jumpScale > 1 then
				continue
			end
			local clear = true
			for _, offset in { -VAULT_MARGIN, VAULT_MARGIN } do
				local side = heading * offset
				clear = sweepClear(self, ray, launch + side, 12, function(i)
					local t = flight * i / 12
					return launch
						+ horizontalDelta * (t / flight)
						+ side
						+ Vector3.yAxis * (launchSpeed * t - 0.5 * gravity * t * t)
				end)
				if not clear then
					break
				end
			end
			if clear then
				local points = vaultWaypoints(self, runup, launch, landing, b)
				local plan = self:MakePlan(nil, points, origin, requested, goal, false)
				plan.isVault = true
				plan.takeoffRadius = 0.2
				plan.jumpScale = jumpScale
				return plan
			end
		end
	end
	return nil
end

-- Contact with a thin obstacle can leave no valid walking entry on either side.
-- Validate a vertical takeoff followed by forward motion instead of cancelling forever.
function Jumps:ContactEscape(goal, fromStall)
	local h, root = self.humanoid, self.root
	if not canJump(h) or h.WalkSpeed < 1 then
		return nil
	end
	local origin = root.Position
	local ray = self:Filters()
	if not fromStall and #self:BodyOverlaps(origin) == 0 then
		return nil
	end
	local gravity, height = jumpPhysics(h)
	if height < 1 then
		return nil
	end
	local launchSpeed = math.sqrt(2 * gravity * height)
	local duration = 2 * launchSpeed / gravity
	local hold = math.min(0.14, duration * 0.3)
	local range = math.min(h.WalkSpeed * (duration - hold) * 0.9, Config.PathMaximumJumpDistance)
	local toward = Math.HorizontalUnit(goal - origin) or Vector3.xAxis
	for _, angle in ESCAPE_ANGLES do
		local c, s = math.cos(angle), math.sin(angle)
		local direction = Vector3.new(toward.X * c - toward.Z * s, 0, toward.X * s + toward.Z * c)
		local landing = self:Center(origin + direction * range)
		if not landing or not self:Stand(landing) or self:Forbidden(origin, landing) then
			continue
		end
		local discriminant = launchSpeed ^ 2 - 2 * gravity * (landing.Y - origin.Y)
		if discriminant <= 0 then
			continue
		end
		local flight = (launchSpeed + math.sqrt(discriminant)) / gravity
		local speed = Math.HorizontalDistance(origin, landing) / math.max(flight - hold, 0.01)
		if speed > h.WalkSpeed or flight < hold + 0.1 then
			continue
		end
		local clear = sweepClear(self, ray, origin, 18, function(i)
			local t = flight * i / 18
			return origin
				+ direction * (speed * math.max(0, t - hold))
				+ Vector3.yAxis * (launchSpeed * t - 0.5 * gravity * t * t)
		end)
		if clear then
			local floor = landing - Vector3.yAxis * self.clearance
			local plan = self:MakePlan(nil, { PathWaypoint.new(floor, JUMP) }, origin, goal, floor, false)
			plan.isVault, plan.isEscape = true, true
			plan.takeoffHold, plan.jumpScale = hold, speed / h.WalkSpeed
			return plan
		end
	end
	return nil
end

return Jumps
