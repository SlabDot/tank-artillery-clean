--!strict
--!optimize 2

local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Config)
local Diagnostics = require(script.Parent.Diagnostics)
local Types = require(script.Parent.Types)
local Sight = require(script.Sight)

type DifficultyProfile = Types.DifficultyProfile
type InvestigationCue = Types.InvestigationCue
type NoiseCue = Types.NoiseCue
type TargetSnapshot = Types.TargetSnapshot
type SightRecord = Sight.SightRecord

type PlayerRegistry = {
	GetPlayers: (self: any) -> {Player},
	GetSnapshot: (self: any, player: Player) -> TargetSnapshot?,
	GetSnapshots: (self: any) -> {TargetSnapshot},
}

local Perception = {}
Perception.__index = Perception

for name, method in Sight do
	Perception[name] = method
end

function Perception.new(
	joeModel: Model,
	rootPart: BasePart,
	registry: PlayerRegistry,
	profile: DifficultyProfile
): any
	local raycastParams = RaycastParams.new()
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	raycastParams.FilterDescendantsInstances = {joeModel}

	return setmetatable({
		joeModel = joeModel,
		rootPart = rootPart,
		registry = registry,
		profile = profile,
		raycastParams = raycastParams,
		extraExclusions = {},
		scanAccumulator = math.random() * Config.VisionScanInterval,
		targetPlayer = nil,
		targetCharacter = nil,
		visibleTarget = nil,
		lastSeenPosition = nil,
		lastSeenVelocity = Vector3.zero,
		lastSeenAt = 0,
		lastSightBlocker = nil,
		smoothedVelocity = Vector3.zero,
		velocityHistory = {},
		sightRecords = {},
		noiseCue = nil,
		visualCue = nil,
	}, Perception)
end

function Perception.GetSnapshot(self: any, player: Player): TargetSnapshot?
	return self.registry:GetSnapshot(player)
end

function Perception.UpdateVelocity(self: any, player: Player, velocity: Vector3)
	if self.targetPlayer ~= player then
		table.clear(self.velocityHistory)
		self.smoothedVelocity = Vector3.zero
	end

	table.insert(self.velocityHistory, velocity)
	if #self.velocityHistory > Config.VelocityHistorySize then
		table.remove(self.velocityHistory, 1)
	end

	local sum = Vector3.zero
	for _, sample in self.velocityHistory do
		sum += sample
	end
	self.smoothedVelocity = sum / #self.velocityHistory
end

function Perception.Update(self: any, deltaTime: number): (TargetSnapshot?, InvestigationCue?)
	self.scanAccumulator += deltaTime
	if self.scanAccumulator < Config.VisionScanInterval then
		return self:GetTarget(), nil
	end
	local scanDelta = math.min(self.scanAccumulator, Config.VisionScanInterval * 2)
	self.scanAccumulator %= Config.VisionScanInterval

	local snapshots: {TargetSnapshot} = self.registry:GetSnapshots()
	local eligible: {[Player]: boolean} = {}
	for _, snapshot in snapshots do
		eligible[snapshot.player] = true
	end
	for player in self.sightRecords do
		if not eligible[player] then
			self.sightRecords[player] = nil
		end
	end

	local lockedPlayer: Player? = self.targetPlayer
	local lockedSnapshot = lockedPlayer and self:GetSnapshot(lockedPlayer) or nil
	if lockedPlayer and (not lockedSnapshot or lockedSnapshot.character ~= self.targetCharacter) then
		self:ForgetTarget()
		lockedPlayer = nil
	end

	local selected: TargetSnapshot? = nil
	local lockedConfirmed: TargetSnapshot? = nil
	local lockedDistance = math.huge
	local nearestOther: TargetSnapshot? = nil
	local nearestOtherDistance = math.huge
	local newVisualCue: InvestigationCue? = nil
	for _, snapshot in snapshots do
		local record: SightRecord? = self.sightRecords[snapshot.player]
		if not record or record.character ~= snapshot.character then
			record = {
				character = snapshot.character,
				confidence = 0,
				cueIssued = false,
				confirmed = false,
				lastVisiblePosition = nil,
			}
			self.sightRecords[snapshot.player] = record
		end

		local isLocked = snapshot.player == lockedPlayer
		local distance = (snapshot.position - self.rootPart.Position).Magnitude
		local canChallengeLock = lockedPlayer ~= nil
			and not isLocked
			and distance <= Config.CatchRange
		local priorCue = self.visualCue
		local confirmed, measuredDistance, blocker = self:UpdateSightRecord(
			snapshot,
			record,
			scanDelta,
			not isLocked and not canChallengeLock,
			isLocked
		)
		if self.visualCue ~= priorCue then
			newVisualCue = self.visualCue
		end
		if isLocked then
			self.lastSightBlocker = if confirmed then nil else blocker
			if confirmed then
				lockedConfirmed = snapshot
				lockedDistance = measuredDistance
			end
		elseif confirmed and measuredDistance < nearestOtherDistance then
			nearestOther = snapshot
			nearestOtherDistance = measuredDistance
		end
	end

	if lockedConfirmed then
		selected = lockedConfirmed
		if nearestOther
			and nearestOtherDistance <= Config.CatchRange
			and nearestOtherDistance < lockedDistance
		then
			selected = nearestOther
		end
	else
		selected = nearestOther
	end
	if selected and selected.player ~= lockedPlayer then
		self.lastSightBlocker = nil
	end

	self.visibleTarget = selected
	if selected then
		self:UpdateVelocity(selected.player, selected.velocity)
		self.targetPlayer = selected.player
		self.targetCharacter = selected.character
		selected.velocity = self.smoothedVelocity
		self.lastSeenPosition = selected.position
		self.lastSeenVelocity = self.smoothedVelocity
		self.lastSeenAt = os.clock()
		local record: SightRecord? = self.sightRecords[selected.player]
		if record then
			record.confidence = 1
			record.cueIssued = true
			record.confirmed = true
		end
		if self.visualCue and self.visualCue.player == selected.player then
			self.visualCue = nil
			newVisualCue = nil
		end
	end

	return selected, newVisualCue
end

function Perception.GetTarget(self: any): TargetSnapshot?
	local target: TargetSnapshot? = self.visibleTarget
	if not target then
		return nil
	end
	local current = self:GetSnapshot(target.player)
	if not current or current.character ~= target.character
		or current.humanoid.Health <= 0 or not current.character:IsDescendantOf(Workspace) then
		self:ForgetTarget()
		return nil
	end
	-- Validate and return the same current snapshot; sight memory is updated by scans.
	current.velocity = self.smoothedVelocity
	return current
end

function Perception.GetSightRecord(self: any, player: Player): SightRecord?
	return self.sightRecords[player]
end

function Perception.GetTargetPlayer(self: any): Player?
	return self.targetPlayer
end

function Perception.GetLastSeenPosition(self: any): Vector3?
	return self.lastSeenPosition
end

function Perception.GetLastSeenVelocity(self: any): Vector3
	return self.lastSeenVelocity
end

function Perception.GetLastSeenAt(self: any): number
	return self.lastSeenAt
end

function Perception.GetLastSightBlocker(self: any): Instance?
	return self.lastSightBlocker
end

function Perception.HasClearSight(self: any, snapshot: TargetSnapshot): boolean
	return self:CanSeeSnapshot(snapshot, false)
end

function Perception.ForgetTarget(self: any)
	local targetPlayer: Player? = self.targetPlayer
	self.targetPlayer = nil
	self.targetCharacter = nil
	self.visibleTarget = nil
	self.lastSeenPosition = nil
	self.lastSeenVelocity = Vector3.zero
	self.lastSeenAt = 0
	self.lastSightBlocker = nil
	self.smoothedVelocity = Vector3.zero
	table.clear(self.velocityHistory)
	if targetPlayer then
		local record: SightRecord? = self.sightRecords[targetPlayer]
		if record then
			record.confidence = 0
			record.cueIssued = false
			record.confirmed = false
		end
	end
end

function Perception.HearNoise(self: any, cue: NoiseCue): boolean
	if not cue.global and (cue.position - self.rootPart.Position).Magnitude > self.profile.HearingRange * cue.strength then
		return false
	end
	local current = self:GetNoiseCue()
	if current and current.strength > cue.strength then
		return false
	end

	local angle = math.random() * math.pi * 2
	local radius = math.random() * Config.NoisePositionUncertainty
	self.noiseCue = {
		kind = "sound",
		player = cue.player,
		position = cue.position + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius),
		strength = cue.strength,
		timestamp = cue.timestamp,
		expiresAt = cue.timestamp + Config.NoiseCueLifetime,
	}
	Diagnostics.Record("contactAccepted", {
		kind = "sound",
		userId = cue.player.UserId,
		position = self.noiseCue.position,
	})
	return true
end

function Perception.GetNoiseCue(self: any): NoiseCue?
	local cue: InvestigationCue? = self.noiseCue
	if cue and os.clock() > cue.expiresAt then
		self.noiseCue = nil
		return nil
	end
	return cue
end

function Perception.GetInvestigationCue(self: any): InvestigationCue?
	local now = os.clock()
	local visualCue: InvestigationCue? = self.visualCue
	if visualCue and now > visualCue.expiresAt then
		self.visualCue = nil
		visualCue = nil
	end
	local noiseCue: InvestigationCue? = self.noiseCue
	if noiseCue and now > noiseCue.expiresAt then
		self.noiseCue = nil
		noiseCue = nil
	end
	if visualCue and noiseCue then
		return visualCue.timestamp >= noiseCue.timestamp and visualCue or noiseCue
	end
	return visualCue or noiseCue
end

function Perception.ConsumeInvestigationCue(self: any): InvestigationCue?
	local cue = self:GetInvestigationCue()
	if cue == self.visualCue then
		self.visualCue = nil
	elseif cue == self.noiseCue then
		self.noiseCue = nil
	end
	return cue
end

function Perception.ClearCues(self: any)
	self.visualCue = nil
	self.noiseCue = nil
end

function Perception.SetVisionExclusions(self: any, exclusions: {Instance})
	self.extraExclusions = table.clone(exclusions)
end

function Perception.Destroy(self: any)
	self:ForgetTarget()
	self.noiseCue = nil
	self.visualCue = nil
	table.clear(self.sightRecords)
	table.clear(self.extraExclusions)
end

return Perception
