--!strict
--!optimize 2

local Config = require(script.Parent.Config)
local Diagnostics = require(script.Parent.Diagnostics)
local Grouping = require(script.Grouping)
local Model = require(script.Model)
local RouteSafety = require(script.RouteSafety)
local Types = require(script.Parent.Types)

type DifficultyProfile = Types.DifficultyProfile
type PlayerRecord = Model.PlayerRecord
type StrategicGroup = Model.StrategicGroup
type StrategicIntent = Types.StrategicIntent
type TargetSnapshot = Types.TargetSnapshot

local getActive = Model.GetActive
local getEvidence = Model.GetEvidence
local getReachabilityKey = Model.GetReachabilityKey

local Strategy = {}
Strategy.__index = Strategy

for _, methods in {Grouping, RouteSafety} :: {{[string]: any}} do
	for name, method in methods do
		Strategy[name] = method
	end
end

local function findOrCreateRecord(self: any, player: Player, now: number): PlayerRecord?
	local record: PlayerRecord? = self.playerRecords[player]
	if record then
		return record
	end
	local snapshot = self.registry:GetSnapshot(player)
	if not snapshot then
		return nil
	end
	self:UpdatePlayerRecords({snapshot}, now)
	return self.playerRecords[player]
end

function Strategy.new(registry: any, profile: DifficultyProfile, routeNetwork: any): any
	local configuredSeed = Diagnostics.GetSeed()
	return setmetatable({
		registry = registry,
		profile = profile,
		routeNetwork = routeNetwork,
		playerRecords = {},
		groups = {},
		currentGroupId = nil,
		focusStartedAt = 0,
		updateAccumulator = profile.StrategicUpdateInterval,
		nextGroupId = 1,
		random = configuredSeed and Random.new(configuredSeed) or Random.new(),
	}, Strategy)
end

function Strategy.GetPressureKey(self: any, group: StrategicGroup): string
	if group.area.environment == "outdoor" then
		return "outdoor:" .. group.sectorId
	end
	return "indoor"
end

function Strategy.GetReadyAt(self: any, record: PlayerRecord, group: StrategicGroup, now: number): number
	local key = getReachabilityKey(group.area.environment, group.area.floor, group.sectorId)
	local readyAt = record.readyAtByArea[key]
	if readyAt then
		return readyAt
	end
	local minimum = self.profile.SilentCoreDelayMinimum
	local maximum = self.profile.SilentCoreDelayMaximum
	if group.territoryBand == "beyond" then
		minimum = self.profile.SilentOutskirtsDelayMinimum
		maximum = self.profile.SilentOutskirtsDelayMaximum
	end
	readyAt = now + self.random:NextNumber(minimum, maximum)
	record.readyAtByArea[key] = readyAt
	return readyAt
end

function Strategy.IsGroupPressureEligible(self: any, group: StrategicGroup, now: number): boolean
	if now < group.unreachableUntil then
		return false
	end
	local evidence = getEvidence(group, now)
	local key = self:GetPressureKey(group)
	local reachabilityKey = getReachabilityKey(group.area.environment, group.area.floor, group.sectorId)
	for _, player in group.players do
		local record: PlayerRecord? = self.playerRecords[player]
		if not record or now < (record.unreachableUntilByArea[reachabilityKey] or 0) then
			return false
		end
		if evidence == "none" and now < self:GetReadyAt(record, group, now) then
			return false
		end
		local cooldown = getActive(record, now)
			and self.profile.ActivePressureCooldown
			or self.profile.InactivePressureCooldown
		if now - (record.pressuredAtByArea[key] or -math.huge) < cooldown then
			return false
		end
	end
	return true
end

function Strategy.GetIntentForGroup(self: any, group: StrategicGroup, now: number): StrategicIntent
	local memberUserIds: {number} = {}
	for _, player in group.players do
		table.insert(memberUserIds, player.UserId)
	end
	local evidence, evidenceAge = getEvidence(group, now)
	return {
		groupId = group.id,
		memberUserIds = memberUserIds,
		environment = group.area.environment,
		floor = group.area.floor,
		sectorId = group.sectorId,
		territoryBand = group.territoryBand,
		activeFraction = group.activeFraction,
		evidence = evidence,
		evidenceAge = evidenceAge,
		outskirts = group.territoryBand == "beyond",
		pressureEligible = self:IsGroupPressureEligible(group, now),
	}
end

function Strategy.GetCurrentIntent(self: any): StrategicIntent?
	local group = self:GetCurrentGroup()
	return group and self:GetIntentForGroup(group, os.clock()) or nil
end

function Strategy.GetIntentForPlayer(self: any, player: Player): StrategicIntent?
	local group = self:GetGroupForPlayer(player)
	return group and self:GetIntentForGroup(group, os.clock()) or nil
end

function Strategy.ScoreGroup(self: any, group: StrategicGroup, joePosition: Vector3, now: number): number
	local neglect = now - group.leastPressuredAt
	local score = math.clamp(neglect / self.profile.MaximumGroupNeglectDuration, 0, 2) * 4
	score += group.activeFraction * 1.5
	score += math.min(math.log(#group.players + 1) * 0.3, 0.6)

	local anchor = self.routeNetwork:GetGateway(group.sectorId)
	if group.area.environment == "indoor" then
		local routeId = group.area.floor == "ground" and "IndoorGround" or "IndoorMiddle"
		anchor = self.routeNetwork:GetRoute(routeId)[1]
	end
	if anchor then
		score -= math.clamp((joePosition - anchor.position).Magnitude / Config.StrategicDistanceScale, 0, 2) * 1.25
	end

	if now - group.lastSeenAt <= Config.StrategicRecentSeenDuration then
		score += 2
	end
	if now - group.lastHeardAt <= Config.StrategicRecentHeardDuration then
		score += 1
	end
	if now < group.unreachableUntil then
		score -= 3
	end
	if group.id == self.currentGroupId then
		local focusedFor = now - self.focusStartedAt
		score += focusedFor < self.profile.MaximumGroupFocusDuration and 0.75 or -0.75
	end

	return score + group.jitter
end

function Strategy.SelectGroup(self: any, joePosition: Vector3, now: number): StrategicGroup?
	if #self.groups == 0 then
		self.currentGroupId = nil
		return nil
	end

	local current = self:GetCurrentGroup()
	local scores: {[number]: number} = {}
	local bestEligible: StrategicGroup? = nil
	local bestEligibleScore = -math.huge
	local bestAny: StrategicGroup? = nil
	local bestAnyScore = -math.huge
	local overdue: StrategicGroup? = nil
	local overdueAge = -math.huge

	for _, group in self.groups do
		local score = self:ScoreGroup(group, joePosition, now)
		scores[group.id] = score
		if score > bestAnyScore then
			bestAny = group
			bestAnyScore = score
		end
		if self:IsGroupPressureEligible(group, now) then
			if score > bestEligibleScore then
				bestEligible = group
				bestEligibleScore = score
			end
			local age = now - group.leastPressuredAt
			if age >= self.profile.MaximumGroupNeglectDuration and age > overdueAge then
				overdue = group
				overdueAge = age
			end
		end
	end

	local selected = overdue or bestEligible or bestAny
	if current and now - self.focusStartedAt >= self.profile.MaximumGroupFocusDuration then
		local alternate: StrategicGroup? = nil
		local alternateScore = -math.huge
		for _, group in self.groups do
			if group.id ~= current.id
				and self:IsGroupPressureEligible(group, now)
				and (scores[group.id] or -math.huge) > alternateScore
			then
				alternate = group
				alternateScore = scores[group.id]
			end
		end
		if alternate and (not overdue or overdue.id == current.id) then
			selected = alternate
		end
	end
	if not selected then
		return current
	end

	local shouldSwitch = current == nil or now < current.unreachableUntil
	if current and selected.id ~= current.id and not shouldSwitch then
		local selectedEligible = self:IsGroupPressureEligible(selected, now)
		local focusedFor = now - self.focusStartedAt
		if focusedFor >= self.profile.MaximumGroupFocusDuration and selectedEligible then
			shouldSwitch = true
		elseif overdue and overdue.id == selected.id then
			shouldSwitch = true
		elseif focusedFor >= self.profile.MinimumGroupFocusDuration and selectedEligible then
			shouldSwitch = (scores[selected.id] or -math.huge)
				>= (scores[current.id] or -math.huge) + self.profile.GroupSwitchMargin
		end
	end

	if shouldSwitch or not current then
		local previousId = self.currentGroupId
		self.currentGroupId = selected.id
		self.focusStartedAt = now
		Diagnostics.Record("groupSelected", {
			previousGroupId = previousId,
			groupId = selected.id,
			sector = selected.sectorId,
			scores = scores,
			reason = overdue and overdue.id == selected.id and "neglect" or "score",
		})
		return selected
	end
	return current
end

function Strategy.Update(self: any, deltaTime: number, joePosition: Vector3): StrategicIntent?
	self.updateAccumulator += deltaTime
	if self.updateAccumulator < self.profile.StrategicUpdateInterval then
		return self:GetCurrentIntent()
	end
	self.updateAccumulator = 0

	local now = os.clock()
	local snapshots: {TargetSnapshot} = self.registry:GetSnapshots()
	self:UpdatePlayerRecords(snapshots, now)
	self:BuildGroups(snapshots, now)
	local group = self:SelectGroup(joePosition, now)
	return group and self:GetIntentForGroup(group, now) or nil
end

function Strategy.RecordSeen(self: any, player: Player)
	local now = os.clock()
	local record = findOrCreateRecord(self, player, now)
	if record then
		record.lastSeenAt = now
	end
end

function Strategy.RecordHeard(self: any, player: Player)
	local now = os.clock()
	local record = findOrCreateRecord(self, player, now)
	if record then
		record.lastHeardAt = now
	end
end

function Strategy.RecordPressure(
	self: any,
	groupId: number,
	sectorId: string,
	memberUserIds: {number}
)
	local group = self:GetGroup(groupId)
	local now = os.clock()
	local charged: {[number]: boolean} = {}
	for _, userId in memberUserIds do
		charged[userId] = true
	end

	local chargedUserIds: {number} = {}
	for player, record in self.playerRecords do
		if not charged[player.UserId] then
			continue
		end
		local activeGroup = self:GetGroupForPlayer(player)
		if not activeGroup or activeGroup.id ~= groupId or activeGroup.sectorId ~= sectorId then
			continue
		end
		local key = self:GetPressureKey(activeGroup)
		record.pressuredAtByArea[key] = now
		record.lastPressuredAt = now
		table.insert(chargedUserIds, player.UserId)
	end
	if group and #chargedUserIds > 0 then
		group.leastPressuredAt = now
	end
	Diagnostics.Record("pressureRecorded", {
		groupId = groupId,
		sector = sectorId,
		memberUserIds = chargedUserIds,
	})
end

function Strategy.SetGroupUnreachable(self: any, groupId: number?, duration: number?)
	local group = self:GetGroup(groupId)
	if not group then
		return
	end
	local unreachableUntil = os.clock() + (duration or self.profile.FailedAreaCooldown)
	local key = getReachabilityKey(group.area.environment, group.area.floor, group.sectorId)
	group.unreachableUntil = math.max(group.unreachableUntil, unreachableUntil)
	for _, player in group.players do
		local record: PlayerRecord? = self.playerRecords[player]
		if record then
			record.unreachableUntilByArea[key] = math.max(
				record.unreachableUntilByArea[key] or 0,
				unreachableUntil
			)
		end
	end
end

function Strategy.HasOverdueAlternate(self: any, groupId: number): boolean
	local now = os.clock()
	for _, group in self.groups do
		if group.id ~= groupId
			and self:IsGroupPressureEligible(group, now)
			and now - group.leastPressuredAt >= self.profile.MaximumGroupNeglectDuration
		then
			return true
		end
	end
	return false
end

function Strategy.IsOnlyEligibleOutdoorGroup(self: any, groupId: number): boolean
	local group = self:GetGroup(groupId)
	if not group or group.area.environment ~= "outdoor" or #self.groups ~= 1 then
		return false
	end
	return not self:HasOverdueAlternate(groupId)
end

function Strategy.Destroy(self: any)
	table.clear(self.playerRecords)
	table.clear(self.groups)
	self.currentGroupId = nil
end

return Strategy
