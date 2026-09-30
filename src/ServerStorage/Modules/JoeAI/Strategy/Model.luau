--!strict
--!optimize 2

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type Evidence = Types.Evidence
type TargetSnapshot = Types.TargetSnapshot

export type PlayerRecord = {
	lastPosition: Vector3,
	lastActiveAt: number,
	lastSeenAt: number,
	lastHeardAt: number,
	lastPressuredAt: number,
	sectorId: string?,
	territoryBand: string?,
	readyAtByArea: {[string]: number},
	pressuredAtByArea: {[string]: number},
	unreachableUntilByArea: {[string]: number},
}

export type Area = {
	environment: string,
	floor: string,
	cellX: number,
	cellZ: number,
	center: Vector3,
}

export type StrategicGroup = {
	id: number,
	players: {Player},
	snapshots: {TargetSnapshot},
	area: Area,
	sectorId: string,
	territoryBand: string,
	activeFraction: number,
	lastSeenAt: number,
	lastHeardAt: number,
	leastPressuredAt: number,
	unreachableUntil: number,
	createdAt: number,
	jitter: number,
}

local Model = {}

function Model.GetReachabilityKey(environment: string, floor: string, sectorId: string): string
	return table.concat({environment, floor, sectorId}, ":")
end

function Model.GetActive(record: PlayerRecord, now: number): boolean
	return now - record.lastActiveAt <= Config.StrategicInactiveDuration
end

function Model.GetEvidence(group: StrategicGroup, now: number): (Evidence, number)
	local seenAge = now - group.lastSeenAt
	local heardAge = now - group.lastHeardAt
	if seenAge <= Config.StrategicEvidenceSightDuration and seenAge <= heardAge then
		return "seen", seenAge
	end
	if heardAge <= Config.StrategicEvidenceHearingDuration then
		return "heard", heardAge
	end
	return "none", math.huge
end

return Model
