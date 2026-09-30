--!strict
--!optimize 2

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Parent.Config)
local Diagnostics = require(script.Parent.Parent.Diagnostics)
local Types = require(script.Parent.Parent.Types)

type TargetSnapshot = Types.TargetSnapshot

export type SightRecord = {
	character: Model,
	confidence: number,
	cueIssued: boolean,
	confirmed: boolean,
	lastVisiblePosition: Vector3?,
	lastFraction: number?,
}

local Sight = {}

local function getSightPositions(snapshot: TargetSnapshot): {Vector3}
	local positions: {Vector3} = {snapshot.rootPart.Position}
	local head = snapshot.character:FindFirstChild("Head")
	local torso = snapshot.character:FindFirstChild("UpperTorso")
		or snapshot.character:FindFirstChild("Torso")
	if head and head:IsA("BasePart") then
		table.insert(positions, head.Position)
	end
	if torso and torso:IsA("BasePart") then
		table.insert(positions, torso.Position)
	end
	return positions
end

local function getDistanceMultiplier(distance: number, maximumDistance: number): number
	local alpha = math.clamp(distance / maximumDistance, 0, 1)
	return Config.VisionDistanceMultiplierNear
		+ (Config.VisionDistanceMultiplierFar - Config.VisionDistanceMultiplierNear) * alpha
end

function Sight.TracePoint(
	self: any,
	character: Model,
	origin: Vector3,
	targetPosition: Vector3
): (boolean, Instance?)
	local offset = targetPosition - origin
	local distance = offset.Magnitude
	if distance <= 0.1 then
		return true, nil
	end

	local direction = offset / distance
	local exclusions: {Instance} = {self.joeModel}
	for _, exclusion in self.extraExclusions do
		table.insert(exclusions, exclusion)
	end

	local scanOrigin = origin
	local remaining = distance
	for _ = 1, Config.VisionPierceLimit do
		self.raycastParams.FilterDescendantsInstances = exclusions
		local result = Workspace:Raycast(scanOrigin, direction * remaining, self.raycastParams)
		if not result then
			return true, nil
		end

		local hit = result.Instance
		local hitCharacter = hit:FindFirstAncestorOfClass("Model") :: Model?
		if hit:IsDescendantOf(character) then
			return true, nil
		end

		local isPlayerPart = hitCharacter and Players:GetPlayerFromCharacter(hitCharacter) ~= nil
		local canPierce = hit:IsA("BasePart")
			and hit.Name ~= "pathfind_barrier"
			and not isPlayerPart
			and hit.Transparency >= 1
		if not canPierce then
			return false, hit
		end

		table.insert(exclusions, hit)
		local step = (result.Position - scanOrigin).Magnitude + 0.05
		remaining -= step
		if remaining <= 0 then
			return false, hit
		end
		scanOrigin = result.Position + direction * 0.05
	end

	return false, nil
end

function Sight.MeasureVisibility(
	self: any,
	snapshot: TargetSnapshot,
	requireFieldOfView: boolean
): (number, number, number, Instance?, Vector3?)
	local origin = self.rootPart.Position + Vector3.new(0, 2, 0)
	local offset = snapshot.rootPart.Position - origin
	local distance = offset.Magnitude
	local positions = getSightPositions(snapshot)
	if distance > self.profile.VisionRange then
		return 0, #positions, distance, nil, nil
	end
	if requireFieldOfView and distance > 0.1 then
		local lookVector = self.rootPart.CFrame.LookVector
		if lookVector:Dot(offset / distance) < self.profile.VisionDotThreshold then
			return 0, #positions, distance, nil, nil
		end
	end

	local visibleCount = 0
	local blocker: Instance? = nil
	local visiblePosition: Vector3? = nil
	for _, position in positions do
		local visible, pointBlocker = self:TracePoint(snapshot.character, origin, position)
		if visible then
			visibleCount += 1
			visiblePosition = visiblePosition or position
		elseif not blocker and pointBlocker then
			blocker = pointBlocker
		end
	end
	return visibleCount, #positions, distance, blocker, visiblePosition
end

function Sight.CanSeeSnapshot(
	self: any,
	snapshot: TargetSnapshot,
	requireFieldOfView: boolean
): boolean
	local visibleCount = self:MeasureVisibility(snapshot, requireFieldOfView)
	return visibleCount > 0
end

function Sight.UpdateSightRecord(
	self: any,
	snapshot: TargetSnapshot,
	record: SightRecord,
	scanDelta: number,
	requireFieldOfView: boolean,
	locked: boolean
): (boolean, number, Instance?)
	local visibleCount, totalCount, distance, blocker, visiblePosition = self:MeasureVisibility(
		snapshot,
		requireFieldOfView
	)
	local fraction = totalCount > 0 and visibleCount / totalCount or 0
	local previousConfidence = record.confidence
	record.lastFraction = fraction

	if fraction > 0 then
		local flatVelocity = Vector3.new(snapshot.velocity.X, 0, snapshot.velocity.Z)
		local movementBonus = math.min(flatVelocity.Magnitude / 16, 1)
			* Config.VisionMovementBonusMaximum
		local signal = fraction * getDistanceMultiplier(distance, self.profile.VisionRange)
			+ movementBonus
		record.confidence = math.clamp(
			record.confidence + scanDelta / self.profile.SightConfirmationDuration * signal,
			0,
			1
		)
		record.lastVisiblePosition = visiblePosition
	else
		record.confidence = math.clamp(
			record.confidence
				- scanDelta / self.profile.SightConfirmationDuration * Config.VisionConfidenceDecay,
			0,
			1
		)
	end

	if not record.cueIssued
		and previousConfidence < Config.VisionInvestigationThreshold
		and record.confidence >= Config.VisionInvestigationThreshold
		and record.lastVisiblePosition
	then
		record.cueIssued = true
		self.visualCue = {
			kind = "visual",
			player = snapshot.player,
			position = record.lastVisiblePosition,
			strength = fraction,
			timestamp = os.clock(),
			expiresAt = os.clock() + Config.VisionInvestigationDuration,
		}
		Diagnostics.Record("perceptionThreshold", {
			threshold = "investigate",
			userId = snapshot.player.UserId,
			confidence = record.confidence,
			position = record.lastVisiblePosition,
		})
	elseif record.cueIssued and record.confidence < 0.25 then
		record.cueIssued = false
		Diagnostics.Record("perceptionThreshold", {
			threshold = "reset",
			userId = snapshot.player.UserId,
			confidence = record.confidence,
		})
	end

	local confirmed = fraction > 0
		and (
			locked
			or distance <= Config.VisionImmediateRange
			or record.confidence >= 1
		)
	if confirmed and not record.confirmed then
		Diagnostics.Record("perceptionThreshold", {
			threshold = "confirmed",
			userId = snapshot.player.UserId,
			confidence = record.confidence,
			position = snapshot.position,
		})
	end
	record.confirmed = confirmed
	return confirmed, distance, blocker
end

return Sight
