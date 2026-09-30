--!strict
--!optimize 2

local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Parent.Config)
local Diagnostics = require(script.Parent.Parent.Diagnostics)
local Model = require(script.Parent.Model)
local Types = require(script.Parent.Parent.Types)

type Area = Model.Area
type PlayerRecord = Model.PlayerRecord
type StrategicGroup = Model.StrategicGroup
type TargetSnapshot = Types.TargetSnapshot

local SECTOR_PRIORITY = table.freeze({"north", "east", "south", "west"})

local getActive = Model.GetActive
local getReachabilityKey = Model.GetReachabilityKey

local Grouping = {}

local function getFloor(position: Vector3): string
	local boundaries = Config.StrategicFloorBoundaries
	if position.Y < boundaries[1] then
		return "basement"
	end
	if position.Y < boundaries[2] then
		return "ground"
	end
	if position.Y < boundaries[3] then
		return "middle"
	end
	return "upper"
end

local function getOverlap(left: StrategicGroup, rightPlayers: {Player}): number
	local overlap = 0
	for _, player in rightPlayers do
		if table.find(left.players, player) then
			overlap += 1
		end
	end
	return overlap
end

local function getGroupCenter(snapshots: {TargetSnapshot}): Vector3
	local center = Vector3.zero
	for _, snapshot in snapshots do
		center += snapshot.position
	end
	return center / #snapshots
end

local function getTerritoryBand(position: Vector3): string
	local center = Config.StrategicSectorCenter
	local offset = position - center
	local distance = Vector3.new(offset.X, 0, offset.Z).Magnitude
	if distance <= Config.StrategicCoreRadius then
		return "core"
	end
	if distance <= Config.StrategicOuterRadius then
		return "outer"
	end
	return "beyond"
end

local function getGroupSector(players: {Player}, records: {[Player]: PlayerRecord}, environment: string): string
	if environment == "indoor" then
		return "indoor"
	end
	local counts: {[string]: number} = {}
	for _, player in players do
		local sectorId = records[player].sectorId or "north"
		counts[sectorId] = (counts[sectorId] or 0) + 1
	end
	local selected = "north"
	local bestCount = -1
	for _, sectorId in SECTOR_PRIORITY do
		local count = counts[sectorId] or 0
		if count > bestCount then
			selected = sectorId
			bestCount = count
		end
	end
	return selected
end

function Grouping.ClassifyArea(self: any, position: Vector3): Area
	local filters: {Instance} = {}
	local house = Workspace:FindFirstChild("House")
	local roof = Workspace:FindFirstChild("Roof")
	if house then
		table.insert(filters, house)
	end
	if roof then
		table.insert(filters, roof)
	end

	local indoors = false
	if #filters > 0 then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = filters
		indoors = Workspace:Raycast(
			position + Vector3.new(0, 2, 0),
			Vector3.new(0, Config.StrategicIndoorRayHeight, 0),
			params
		) ~= nil
	end

	local cellSize = Config.StrategicCellSize
	local cellX = math.floor(position.X / cellSize + 0.5)
	local cellZ = math.floor(position.Z / cellSize + 0.5)
	return {
		environment = indoors and "indoor" or "outdoor",
		floor = indoors and getFloor(position) or "outside",
		cellX = cellX,
		cellZ = cellZ,
		center = Vector3.new(cellX * cellSize, position.Y, cellZ * cellSize),
	}
end

function Grouping.UpdatePlayerRecords(self: any, snapshots: {TargetSnapshot}, now: number)
	local present: {[Player]: boolean} = {}
	for _, player in self.registry:GetPlayers() do
		present[player] = true
	end

	for _, snapshot in snapshots do
		local player = snapshot.player
		local record: PlayerRecord? = self.playerRecords[player]
		if not record then
			record = {
				lastPosition = snapshot.position,
				lastActiveAt = now,
				lastSeenAt = -math.huge,
				lastHeardAt = -math.huge,
				lastPressuredAt = now,
				sectorId = nil,
				territoryBand = nil,
				readyAtByArea = {},
				pressuredAtByArea = {},
				unreachableUntilByArea = {},
			}
			self.playerRecords[player] = record
		elseif (snapshot.position - record.lastPosition).Magnitude >= Config.StrategicMovementThreshold then
			record.lastPosition = snapshot.position
			record.lastActiveAt = now
		end

		local area = self:ClassifyArea(snapshot.position)
		if area.environment == "outdoor" then
			record.sectorId = self.routeNetwork:GetSector(snapshot.position, record.sectorId)
			record.territoryBand = getTerritoryBand(snapshot.position)
		else
			record.sectorId = "indoor"
			record.territoryBand = "core"
		end
	end

	for player in self.playerRecords do
		if not present[player] then
			self.playerRecords[player] = nil
		end
	end
end

function Grouping.BuildGroups(self: any, snapshots: {TargetSnapshot}, now: number)
	local previousGroups: {StrategicGroup} = self.groups
	local assigned: {[Player]: boolean} = {}
	local clusters: {{TargetSnapshot}} = {}
	local areas: {[Player]: Area} = {}
	for _, snapshot in snapshots do
		areas[snapshot.player] = self:ClassifyArea(snapshot.position)
	end

	for _, seed in snapshots do
		if assigned[seed.player] then
			continue
		end

		local cluster = {seed}
		assigned[seed.player] = true
		local index = 1
		while index <= #cluster do
			local current = cluster[index]
			local currentArea = areas[current.player]
			for _, candidate in snapshots do
				if assigned[candidate.player] then
					continue
				end
				local candidateArea = areas[candidate.player]
				local adjacentCell = math.abs(currentArea.cellX - candidateArea.cellX)
					+ math.abs(currentArea.cellZ - candidateArea.cellZ) <= 1
				if currentArea.environment == candidateArea.environment
					and currentArea.floor == candidateArea.floor
					and (
						(current.position - candidate.position).Magnitude <= Config.StrategicGroupMergeDistance
						or adjacentCell
					)
				then
					assigned[candidate.player] = true
					table.insert(cluster, candidate)
				end
			end
			index += 1
		end
		table.insert(clusters, cluster)
	end

	local groups: {StrategicGroup} = {}
	local usedPrevious: {[number]: boolean} = {}
	for _, cluster in clusters do
		local players: {Player} = {}
		for _, snapshot in cluster do
			table.insert(players, snapshot.player)
		end

		local matched: StrategicGroup? = nil
		local bestOverlap = 0
		for _, previous in previousGroups do
			if usedPrevious[previous.id] then
				continue
			end
			local overlap = getOverlap(previous, players)
			if overlap > bestOverlap then
				bestOverlap = overlap
				matched = previous
			end
		end

		local groupId: number
		local unreachableUntil = 0
		local createdAt = now
		if matched then
			groupId = matched.id
			createdAt = matched.createdAt
			usedPrevious[groupId] = true
		else
			groupId = self.nextGroupId
			self.nextGroupId += 1
		end

		local exactCenter = getGroupCenter(cluster)
		local area = self:ClassifyArea(exactCenter)
		local memberArea = areas[cluster[1].player]
		area.environment = memberArea.environment
		area.floor = memberArea.floor
		local sectorId = getGroupSector(players, self.playerRecords, area.environment)
		local reachabilityKey = getReachabilityKey(area.environment, area.floor, sectorId)
		local territoryCounts: {[string]: number} = {}
		local activeCount = 0
		local lastSeenAt = -math.huge
		local lastHeardAt = -math.huge
		local leastPressuredAt = now
		for _, player in players do
			local record: PlayerRecord = self.playerRecords[player]
			unreachableUntil = math.max(
				unreachableUntil,
				record.unreachableUntilByArea[reachabilityKey] or 0
			)
			local band = record.territoryBand or "core"
			territoryCounts[band] = (territoryCounts[band] or 0) + 1
			if getActive(record, now) then
				activeCount += 1
			end
			lastSeenAt = math.max(lastSeenAt, record.lastSeenAt)
			lastHeardAt = math.max(lastHeardAt, record.lastHeardAt)
			leastPressuredAt = math.min(leastPressuredAt, record.lastPressuredAt)
		end

		local territoryBand = "core"
		if (territoryCounts.beyond or 0) > 0 then
			territoryBand = "beyond"
		elseif (territoryCounts.outer or 0) > (territoryCounts.core or 0) then
			territoryBand = "outer"
		end

		table.insert(groups, {
			id = groupId,
			players = players,
			snapshots = cluster,
			area = area,
			sectorId = sectorId,
			territoryBand = territoryBand,
			activeFraction = activeCount / #players,
			lastSeenAt = lastSeenAt,
			lastHeardAt = lastHeardAt,
			leastPressuredAt = leastPressuredAt,
			unreachableUntil = unreachableUntil,
			createdAt = createdAt,
			jitter = self.random:NextNumber(-Config.StrategicScoreJitter, Config.StrategicScoreJitter),
		})
	end
	self.groups = groups

	if Diagnostics.IsEnabled() then
		local summary = {}
		for _, group in groups do
			local memberUserIds = {}
			for _, player in group.players do
				table.insert(memberUserIds, player.UserId)
			end
			table.insert(summary, {
				id = group.id,
				sector = group.sectorId,
				territoryBand = group.territoryBand,
				memberUserIds = memberUserIds,
			})
		end
		Diagnostics.Record("groupBuilt", {groupCount = #groups, groups = summary})
	end
end

function Grouping.GetGroup(self: any, groupId: number?): StrategicGroup?
	if not groupId then
		return nil
	end
	for _, group in self.groups do
		if group.id == groupId then
			return group
		end
	end
	return nil
end

function Grouping.GetCurrentGroup(self: any): StrategicGroup?
	return self:GetGroup(self.currentGroupId)
end

function Grouping.GetGroupForPlayer(self: any, player: Player): StrategicGroup?
	for _, group in self.groups do
		if table.find(group.players, player) then
			return group
		end
	end
	return nil
end

return Grouping
