--!nonstrict
--!optimize 2

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Parent.Config)
local Math = require(script.Parent.RouteMath)

local FILTER_REFRESH_INTERVAL = 0.5
local GROUND_CAST_DEPTH = 65
local MINIMUM_SUPPORT_NORMAL = 0.3
local MAXIMUM_WALK_SEGMENT = 64

local Traversal = {}

function Traversal:Filters()
	if not self.ray or os.clock() >= self.filtersAt then
		local excluded = { self.character }
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(excluded, player.Character)
			end
		end
		local ray = RaycastParams.new()
		ray.FilterType = Enum.RaycastFilterType.Exclude
		ray.FilterDescendantsInstances = excluded
		ray.RespectCanCollide = true
		ray.IgnoreWater = true
		ray.CollisionGroup = self.root.CollisionGroup
		local overlap = OverlapParams.new()
		overlap.FilterType = Enum.RaycastFilterType.Exclude
		overlap.FilterDescendantsInstances = excluded
		overlap.RespectCanCollide = true
		overlap.CollisionGroup = self.root.CollisionGroup
		self.ray, self.overlap, self.filtersAt = ray, overlap, os.clock() + FILTER_REFRESH_INTERVAL
	end
	return self.ray, self.overlap
end

function Traversal:Ground(position)
	if not Math.IsFiniteVector3(position) then
		return nil
	end
	local ray = self:Filters()
	local hit = Workspace:Raycast(position + Vector3.yAxis * 0.5, Vector3.yAxis * -GROUND_CAST_DEPTH, ray)
	if not hit or hit.Normal.Y < MINIMUM_SUPPORT_NORMAL then
		return nil
	end
	return hit.Position
end

function Traversal:Center(position)
	local ground = self:Ground(position)
	return ground and ground + Vector3.yAxis * self.clearance
end

function Traversal:Forbidden(a, b)
	local params = self.world:GetContext().Forbidden
	if not params then
		return false
	end
	local delta = b - a
	local length = delta.Magnitude
	local frame = if length > 0.05 then CFrame.lookAlong((a + b) * 0.5, delta) else CFrame.new(a)
	local size = Vector3.new(self.width, Config.AgentParameters.AgentHeight, math.max(length, self.width))
	return #Workspace:GetPartBoundsInBox(frame, size, params) > 0
end

-- Broad-phase boxes include empty space above wedges and inside mesh bounds.
-- Confirm occupied space only when the cheap query reports a possible overlap.
function Traversal:BodyOverlaps(center, box)
	box = box or self.body
	local _, overlap = self:Filters()
	local bounds = Workspace:GetPartBoundsInBox(CFrame.new(center), box, overlap)
	if #bounds == 0 then
		return bounds
	end
	local probe = self.overlapProbe
	if not probe then
		probe = Instance.new("Part")
		probe.Name = "JoeNavigationVolumeProbe"
		probe.Anchored = true
		probe.CanCollide, probe.CanTouch, probe.CanQuery = false, false, false
		probe.Transparency = 1
		probe.Archivable = false
		probe.Parent = Workspace.Terrain
		self.overlapProbe = probe
	end
	if probe.Size ~= box then
		probe.Size = box
	end
	probe.CFrame = CFrame.new(center)
	return Workspace:GetPartsInPart(probe, overlap)
end

function Traversal:Stand(position)
	local center = self:Center(position)
	if not center or self:Forbidden(center, center) then
		return false
	end
	return #self:BodyOverlaps(center + self.probeLift, self.probe) == 0
end

local function closestPointOnBox(part, point)
	local p = part.CFrame:PointToObjectSpace(point)
	local half = part.Size / 2
	return part.CFrame:PointToWorldSpace(
		Vector3.new(math.clamp(p.X, -half.X, half.X), math.clamp(p.Y, -half.Y, half.Y), math.clamp(p.Z, -half.Z, half.Z))
	)
end

-- `wide` validates a shortcut that bypasses the navmesh with the corridor probe;
-- otherwise the narrow probe checks a navmesh segment for geometry it missed.
function Traversal:WalkBetween(from, destination, clearEnd, wide)
	local a, b = self:Center(from), self:Center(destination)
	if not a or not b or self:Forbidden(a, b) then
		return false
	end
	local delta = b - a
	-- A nearby point on another level still needs stairs or a jump route.
	if math.abs(delta.Y) > self.step + Math.HorizontalDistance(a, b) * Config.PathMaximumWalkGrade then
		return false
	end
	if delta.Magnitude < 0.05 then
		return not clearEnd or self:Stand(destination)
	end
	if delta.Magnitude > MAXIMUM_WALK_SEGMENT then
		return false
	end
	local ray = self:Filters()
	if clearEnd and not self:Stand(destination) then
		return false
	end
	local box = if wide then self.corridor else self.probe
	local start = a + self.probeLift
	local direction = Math.HorizontalUnit(delta)
	if direction then
		-- Blockcast ignores parts already overlapping its start, so reject only motion pressing into them.
		for _, part in self:BodyOverlaps(start, box) do
			local away = Math.HorizontalUnit(start - closestPointOnBox(part, start))
			if not away or direction:Dot(away) < -0.05 then
				return false
			end
		end
	end
	if Workspace:Blockcast(CFrame.new(start), box, delta, ray) then
		return false
	end
	local samples = math.max(1, math.ceil(Math.HorizontalDistance(a, b) / 2))
	for i = 0, samples do
		local point = a:Lerp(b, i / samples)
		local floor = Workspace:Raycast(point + Vector3.yAxis, Vector3.yAxis * -(self.clearance + 3), ray)
		if
			not floor
			or floor.Normal.Y < MINIMUM_SUPPORT_NORMAL
			or math.abs(floor.Position.Y - (point.Y - self.clearance)) > self.step
		then
			return false
		end
	end
	return true
end

function Traversal:WalkCorridor(from, destination)
	local segments = math.max(1, math.ceil(Math.HorizontalDistance(from, destination) / 32))
	local previous = from
	for i = 1, segments do
		local point = from:Lerp(destination, i / segments)
		if not self:WalkBetween(previous, point, true) then
			return false
		end
		previous = point
	end
	return true
end

-- Thin geometry the voxel map missed (a pillar, a cabinet side) usually sits
-- beside the corridor. Shift the waypoint sideways instead of rejecting the
-- whole route; genuine barriers such as fences leave no clear alternative.
function Traversal:Sidestep(previous, point, following)
	local heading = Math.HorizontalUnit(point - previous)
	if not heading then
		return nil
	end
	local side = Vector3.new(-heading.Z, 0, heading.X)
	for _, offset in { 1.5, -1.5, 3, -3 } do
		local alternative = self:Ground(point + side * offset)
		if
			alternative
			and math.abs(alternative.Y - point.Y) <= self.step
			and self:WalkBetween(previous, alternative, false)
			and (not following or self:WalkBetween(alternative, following, false))
		then
			return alternative
		end
	end
	return nil
end

return Traversal
