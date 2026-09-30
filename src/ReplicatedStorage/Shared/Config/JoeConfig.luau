--!strict

export type StateSpeeds = {
	Idle: number,
	Routine: number,
	Suspicious: number,
	Chase: number,
	Search: number,
}

export type NoiseProfile = {
	radius: number,
	loudness: number,
}

export type RoutineActivity = {
	id: string,
	weight: number,
	minSeconds: number,
	maxSeconds: number,
	animation: string?,
}

local JoeConfig = {}

-- Studs per second on Joe's Humanoid. Chase is deliberately one stud above the player's sprint
-- speed (GameConfig.Movement.PlayerSprintSpeed = 24): a straight footrace always loses, so the
-- player's outs are corners, doors, hiding spots and stamina. See docs/BALANCE.md.
JoeConfig.Speeds = {
	Idle = 0,
	Routine = 10,
	Suspicious = 13,
	Chase = 25,
	Search = 12,
} :: StateSpeeds

JoeConfig.Perception = {
	FovDegrees = 110,
	-- Beyond SightRange a player contributes no suspicion at all, whatever the lighting.
	SightRange = 70,
	-- Inside this range a player in the cone is confirmed in one tick regardless of distance falloff.
	InstantRange = 12,
	-- Suspicion contribution scales linearly from 1.0 at InstantRange to this at SightRange.
	FalloffAtMaxRange = 0.35,
	-- WorldRoot:Raycast from Joe's head to the target's HRP and Head; a hit on neither means blocked.
	LineOfSightSamples = 2,
	-- Seconds between perception passes. 10 Hz; below 8 Hz players clip through the cone unseen.
	TickSeconds = 0.1,
	-- Multiplier on a crouching target's suspicion contribution.
	CrouchFactor = 0.45,
	-- Multiplier while the target is standing still.
	StillFactor = 0.6,
	-- Multiplier while the target is sprinting.
	SprintFactor = 1.5,
	-- Multiplier while the target is inside a hiding spot Joe did not see them enter.
	HiddenFactor = 0.0,
	-- A player who moves inside a hiding spot leaks this much; camping is not free.
	HiddenMovingFactor = 0.2,
}

JoeConfig.Suspicion = {
	-- Suspicion is 0..1 per player. It rises by RisePerSecond * contribution while seen.
	RisePerSecond = 0.6,
	DecayPerSecond = 0.12,
	-- Suspicion holds flat this long after sight is lost, so one frame behind a pillar is not a reset.
	DecayGraceSeconds = 1.5,
	-- Crossing this enters Suspicious: Joe turns and walks toward the contact point.
	SuspiciousAt = 0.35,
	-- Crossing this confirms the player and enters Chase.
	ChaseAt = 1.0,
	-- Chase drops back to Search below this, so a brief break in line of sight does not reset Joe.
	ChaseDropAt = 0.5,
	-- Seconds Joe stares at a Suspicious contact before committing or shrugging it off.
	InvestigateSeconds = 6,
}

JoeConfig.Chase = {
	-- Seconds between path recomputes while chasing; lower feels psychic, higher feels stupid.
	RepathSeconds = 0.45,
	-- Studs from the target's HRP at which a grab is attempted.
	GrabReach = 4.5,
	-- Seconds between grab attempts, so one whiff is survivable.
	GrabCooldown = 1.5,
	-- Joe keeps chasing this long after losing line of sight before dropping to Search.
	LostSightGraceSeconds = 3,
	-- Joe gives up a chase that has run this long with no grab and no sight.
	MaxChaseSeconds = 45,
	-- After giving up, Joe will not re-enter Chase on the same player for this long below ChaseAt.
	GiveUpCooldownSeconds = 12,
}

JoeConfig.Search = {
	-- Positions checked after losing the player: last known position first, then hiding spots,
	-- then room exits, then adjacent rooms.
	Waypoints = 5,
	-- Studs around the last known position that hiding spots and exits are gathered from.
	Radius = 30,
	-- Seconds Joe pauses and looks around at each waypoint.
	DwellSeconds = 3,
	-- Total search budget; when it expires Joe returns to Routine.
	MaxSeconds = 35,
	-- Chance Joe opens a closet or looks under furniture at a waypoint instead of just scanning.
	CheckHidingSpotChance = 0.6,
}

-- Radius (studs) at which a noise is loud enough for Joe to register, and its 0..1 weight.
-- StimulusKit applies a linear falloff to zero at `radius`; the weight decides whether the
-- result crosses Suspicion.SuspiciousAt on its own.
JoeConfig.Hearing = {
	Footstep = { radius = 18, loudness = 0.06 },
	Sprint = { radius = 40, loudness = 0.18 },
	Door = { radius = 30, loudness = 0.15 },
	Drop = { radius = 25, loudness = 0.20 },
	Throw = { radius = 60, loudness = 0.55 },
	Break = { radius = 80, loudness = 1.00 },
	Craft = { radius = 20, loudness = 0.12 },
	Scripted = { radius = 250, loudness = 1.00 },
} :: { [string]: NoiseProfile }

-- Joe's hardest difficulty hears this far; a Hearing radius is scaled against it.
JoeConfig.HearingReferenceRange = 60

JoeConfig.Routine = {
	-- Weighted-random activity pick each time the current one ends.
	Activities = {
		{ id = "WalkRoom", weight = 30, minSeconds = 6, maxSeconds = 14 },
		{ id = "DwellRoom", weight = 20, minSeconds = 8, maxSeconds = 25, animation = "Idle" },
		{ id = "UseFurniture", weight = 14, minSeconds = 10, maxSeconds = 22, animation = "Sit" },
		{ id = "InspectObject", weight = 12, minSeconds = 4, maxSeconds = 9, animation = "Inspect" },
		{ id = "PatrolFloor", weight = 10, minSeconds = 20, maxSeconds = 40 },
		{ id = "WalkOutside", weight = 9, minSeconds = 25, maxSeconds = 50 },
		{ id = "Linger", weight = 5, minSeconds = 3, maxSeconds = 6 },
	} :: { RoutineActivity },
	-- A room's pick weight is multiplied by this immediately after Joe visits it, and recovers
	-- by RecencyRecoveryPerVisit toward 1 on every later pick. This is what stops a fixed patrol loop.
	RecencyPenalty = 0.15,
	RecencyRecoveryPerVisit = 0.25,
	-- Chance Joe abandons the current activity early on any given second, so dwell times are not readable.
	-- Also applies to the walk there: he can give up on a destination halfway and pick another.
	AbandonChancePerSecond = 0.015,
	-- A room's pick weight is divided by (1 + distance / this), so nearby rooms are likelier without
	-- the far side of the house ever being ruled out.
	RoomDistanceFalloff = 140,
	-- Chance per second that Joe closes a door he walks through behind him.
	CloseDoorChance = 0.35,
}

JoeConfig.Stun = {
	-- Seconds Joe is out of action per cause. He is immune to further stuns while stunned.
	Sabotage = 12,
	Trap = 5,
	Item = 8,
	-- Seconds after a stun ends before Joe can be stunned again by anything.
	ImmunitySeconds = 30,
	-- Hard per-round cap across the whole team; Joe can never be permanently disabled.
	MaxPerRound = 6,
	-- Per-player cap in one round.
	MaxPerPlayer = 2,
	-- Suspicion Joe gains on the stunning player, so sabotage is not consequence-free.
	SuspicionOnStun = 0.7,
	-- A distract redirects Joe to a position without disabling him.
	DistractSeconds = 6,
	DistractCooldown = 45,
	-- Rigging furniture Joe uses: the item it takes, the hold, and how close Joe must come to set it off.
	SabotageItem = "Cutters",
	SabotageHoldSeconds = 3,
	SabotageTriggerRadius = 5,
}

-- Joe drives to the Power Plant, leaving the house safe for a bounded window.
JoeConfig.Trip = {
	-- Chance evaluated once per CheckSeconds while Joe is in Routine.
	ChancePerCheck = 0.18,
	CheckSeconds = 90,
	-- No trip before this many seconds into a round, so the opening is never trivially safe.
	EarliestSeconds = 120,
	-- No trip starts after this, so the endgame is never trivially safe either.
	LatestSeconds = 480,
	MinAwaySeconds = 70,
	MaxAwaySeconds = 130,
	-- Seconds of the walk-to-car, enter and drive-off sequence; players can see it coming.
	DepartureSeconds = 15,
	-- Trips per round.
	MaxPerRound = 2,
	-- Joe never leaves while any player is Chased or Suspicious above this.
	SuspicionVeto = 0.3,
}

JoeConfig.Locomotion = {
	-- PathfindingService agent parameters sized to Joe's rig.
	AgentRadius = 3,
	AgentHeight = 6,
	AgentCanJump = true,
	AgentCanClimb = true,
	WaypointSpacing = 4,
	-- Seconds without progress along the current waypoint before the path is treated as blocked.
	StuckSeconds = 1.2,
	-- Studs of forward progress that counts as unstuck.
	StuckThreshold = 1.5,
	-- Consecutive failed paths before Joe teleports to the nearest node on the room graph.
	FailuresBeforeRecover = 3,
	-- Studs at which a waypoint counts as reached.
	WaypointReached = 3,
}

JoeConfig.Hiding = {
	-- Studs from the spot, with line of sight, for Joe to have SEEN a player climb in. A seen
	-- entry leaves them targetable, so he walks over and opens it.
	SeenRadius = 45,
	-- Leaning out to look trades cover for information.
	PeekExposes = true,
	-- Seconds before the same player may enter a spot again, so it cannot be flicked on and off
	-- in front of him.
	ReEnterCooldown = 1.5,
}

JoeConfig.Interaction = {
	-- Seconds Joe spends opening a door before he can walk through it.
	DoorOpenSeconds = 0.8,
	-- Studs at which Joe starts opening a door in his path.
	DoorReach = 8,
	-- Seconds to break a door a player locked or barricaded.
	ForceDoorSeconds = 4,
	-- Joe only forces doors while chasing.
	ForceDoorRequiresChase = true,
}

return JoeConfig
