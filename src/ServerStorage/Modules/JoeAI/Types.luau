--!strict
--!optimize 2

-- // Types

export type State = "idle" | "roaming" | "investigating" | "shocked" | "chasing" | "jumpscare" | "tvEvent" | "carEvent" | "dormant" | "activity"
export type Difficulty = "Easy" | "Medium" | "Hard"
export type PursuitResult = "caught" | "lost" | "unreachable" | "investigate" | "cancelled"
export type NavigationResult = "arrived" | "cancelled" | "noPath" | "stuck"
export type Evidence = "none" | "heard" | "seen"

export type DifficultyProfile = {
	VisionRange: number,
	VisionDotThreshold: number,
	ChaseWalkSpeed: number,
	SearchDuration: number,
	SearchRouteCount: number,
	HearingRange: number,
	StrategicUpdateInterval: number,
	MinimumGroupFocusDuration: number,
	MaximumGroupFocusDuration: number,
	MaximumGroupNeglectDuration: number,
	GroupSwitchMargin: number,
	UnseenStandoffDistance: number,
	FailedAreaCooldown: number,
	MaxSearchPathFailures: number,
	SilentCoreDelayMinimum: number,
	SilentCoreDelayMaximum: number,
	SilentOutskirtsDelayMinimum: number,
	SilentOutskirtsDelayMaximum: number,
	SweepDuration: number,
	MaxSweepLegs: number,
	ActivePressureCooldown: number,
	InactivePressureCooldown: number,
	MaxApproachPath: number,
	SightConfirmationDuration: number,
}

export type TargetSnapshot = {
	player: Player,
	character: Model,
	rootPart: BasePart,
	humanoid: Humanoid,
	position: Vector3,
	velocity: Vector3,
}

export type NoiseCue = {
	player: Player,
	position: Vector3,
	strength: number,
	timestamp: number,
	-- Heard at any distance: alarms and other house-wide events.
	global: boolean?,
}

export type InvestigationCue = {
	kind: "sound" | "visual",
	player: Player,
	position: Vector3,
	strength: number,
	timestamp: number,
	expiresAt: number,
	global: boolean?,
}

export type RouteNode = {
	id: string,
	routeId: string,
	order: number,
	sectorId: string,
	role: string,
	environment: string,
	floor: string,
	canDwell: boolean,
	instance: BasePart,
	position: Vector3,
}

export type StrategicIntent = {
	groupId: number,
	memberUserIds: {number},
	environment: string,
	floor: string,
	sectorId: string,
	territoryBand: string,
	activeFraction: number,
	evidence: "none" | "heard" | "seen",
	evidenceAge: number,
	outskirts: boolean,
	pressureEligible: boolean,
}

export type PressurePhase = "ambient" | "approach" | "sweep" | "disengage" | "cooldown"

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
	authorization: "hidden" | "heard" | "seen",
	pressureAllowed: boolean,
	pressureRecorded: boolean,
}

export type ActivityChoice = {
	key: string,
	state: string,
	position: Vector3,
	groupId: number,
	duration: number,
	planId: number?,
	phase: PressurePhase?,
	nodeId: string?,
	deadline: number?,
	appliesPressure: boolean?,
	memberUserIds: {number}?,
	sectorId: string?,
	cancelOnGroupChange: boolean?,
	destinationSource: "authoredNode" | "eventPoint"?,
	safetyCancelled: boolean?,
	-- Reuses the route validated during activity selection instead of computing
	-- the same path a second time when movement begins.
	preparedWaypoints: {PathWaypoint}?,
	spot: BasePart?,
}

export type PlayerRegistry = {
	Start: (self: PlayerRegistry) -> (),
	SetFilter: (self: PlayerRegistry, filter: ((Player) -> boolean)?) -> (),
	Ignore: (self: PlayerRegistry, player: Player, seconds: number) -> (),
	IsEligible: (self: PlayerRegistry, player: Player) -> boolean,
	GetPlayers: (self: PlayerRegistry) -> {Player},
	GetSnapshot: (self: PlayerRegistry, player: Player) -> TargetSnapshot?,
	GetSnapshots: (self: PlayerRegistry) -> {TargetSnapshot},
	Destroy: (self: PlayerRegistry) -> (),
}

return {}
