--!strict
--!optimize 2

local Types = require(script.Parent.Parent.Types)

type NavigationResult = Types.NavigationResult
type PressurePhase = Types.PressurePhase

export type PressureAuthorization = "hidden" | "heard" | "seen"

export type PressurePlan = {
	id: number,
	groupId: number,
	memberUserIds: {number},
	sectorId: string,
	phase: PressurePhase,
	routeId: string,
	approachNodeId: string,
	sweepNodeIds: {string},
	nodeIndex: number,
	retreatNodeId: string,
	sweepDeadline: number,
	authorization: PressureAuthorization,
	pressureAllowed: boolean,
	pressureRecorded: boolean,
}

export type AmbientPlan = {
	id: number,
	phase: PressurePhase,
	nodeIds: {string},
	nodeIndex: number,
	isStaging: boolean?,
}

local Common = {}

function Common.GetPathResult(planner: any, position: Vector3): ({PathWaypoint}?, number?, NavigationResult)
	local generation = planner.generation
	if planner.destroyed then
		return nil, nil, "cancelled"
	end
	local waypoints, cost, result = planner.navigation:ComputePathWithCost(position)
	if planner.destroyed or planner.generation ~= generation then
		return nil, nil, "cancelled"
	end
	return waypoints, cost, result
end

function Common.Contains(values: {string}, value: string): boolean
	return table.find(values, value) ~= nil
end

return Common
