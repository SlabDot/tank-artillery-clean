--!strict

export type Phase = "Lobby" | "Countdown" | "Active" | "Ending"

export type DifficultyId = "Easy" | "Normal" | "Hard"

export type Difficulty = {
	id: DifficultyId,
	name: string,
	healthAfterCatch: { number },
	graceSeconds: number,
}

-- "Hold" completes on a timed prompt hold; "Code" opens a keypad whose answer is generated each round.
export type ObjectiveKind = "Hold" | "Code"

export type Objective = {
	id: string,
	name: string,
	room: string,
	kind: ObjectiveKind,
	requires: { string },
	requiresItem: string?,
	holdSeconds: number,
	noise: string,
	currency: number,
	-- Counts toward the house keys; the EXIT door opens when every key objective is done.
	key: boolean?,
	-- DoorId that DoorService unlocks when this objective completes.
	unlocksDoor: string?,
}

local RoundConfig = {}

RoundConfig.Party = {
	MinPlayers = 2,
	MaxPlayers = 4,
	-- Seconds the queue waits for MaxPlayers once MinPlayers are ready before starting anyway.
	FillSeconds = 30,
	-- A solo player can start after this long if nobody else queues, at HouseScaling's 1-player values.
	SoloFallbackSeconds = 90,
	AllowSolo = true,
}

-- Seconds each phase lasts. Active is the round clock players see.
RoundConfig.Phases = {
	Countdown = 10,
	Active = 900,
	Ending = 20,
	-- Seconds in the lobby between rounds before the queue reopens.
	LobbyCooldown = 20,
}

RoundConfig.Timing = {
	-- Joe stays in Idle for this long after the round starts, so nobody is grabbed at spawn.
	JoeGraceSeconds = 20,
	-- Last N seconds of Active: Joe's chase gives up slower and exits stay lit, to force an ending.
	EndgameSeconds = 120,
	EndgameChaseGiveUpMultiplier = 1.6,
	-- Seconds of standing in an exit zone to escape; interrupted by taking a grab.
	EscapeHoldSeconds = 5,
	-- After the first escape, everyone else has this long before the round force-ends.
	EscapeGraceSeconds = 60,
}

-- Per player count, so a 2-player round is not a 4-player round with fewer hands.
RoundConfig.HouseScaling = {
	[1] = { materialNodeMultiplier = 0.7, joeSpeedMultiplier = 0.92 },
	[2] = { materialNodeMultiplier = 0.85, joeSpeedMultiplier = 0.96 },
	[3] = { materialNodeMultiplier = 1.0, joeSpeedMultiplier = 1.0 },
	[4] = { materialNodeMultiplier = 1.15, joeSpeedMultiplier = 1.04 },
}

-- How forgiving Joe's grab is. `healthAfterCatch[n]` is the fraction of max health a player is
-- left on after their nth catch, so its length is how many catches they survive; the next one
-- ends their round. An empty list means the first grab is final. `graceSeconds` is how long Joe
-- stops treating them as a target after a survivable catch, measured from the teleport.
RoundConfig.Difficulty = {
	Default = "Normal" :: DifficultyId,
	Order = { "Easy", "Normal", "Hard" } :: { DifficultyId },
	Tiers = {
		Easy = {
			id = "Easy",
			name = "Easy",
			healthAfterCatch = { 0.75, 0.5, 0.25 },
			graceSeconds = 15,
		},
		Normal = {
			id = "Normal",
			name = "Normal",
			healthAfterCatch = { 0.6, 0.3 },
			graceSeconds = 10,
		},
		Hard = {
			id = "Hard",
			name = "Hard",
			healthAfterCatch = {},
			graceSeconds = 0,
		},
	} :: { [DifficultyId]: Difficulty },
}

-- A round ends the moment any of these is true; they are checked in this order.
RoundConfig.EndConditions = {
	-- Every player who is still alive has reached an exit.
	AllEscaped = { outcome = "Escaped", win = true },
	-- Every player is caught or bled out.
	AllCaught = { outcome = "Caught", win = false },
	-- Phases.Active expired.
	TimeUp = { outcome = "TimeUp", win = false },
}

-- A win is recorded per player, not per round: an escapee wins even if the team is wiped.
RoundConfig.Scoring = {
	EscapeCountsAsWin = true,
	-- The whole team gets this flag when every objective was completed, for quests and stats.
	FullClearBonus = true,
}

-- Objectives are authored per house layout; `room` is a RoomGraph node name. `requires` lists
-- objective ids that must be complete first. The keys can be found in any order: one behind the
-- Button Room chain, one down the basement hatch.
RoundConfig.Objectives = {
	{
		id = "SecondKey",
		name = "Take the key from the upstairs table",
		room = "SecondKeyRoom",
		kind = "Hold",
		requires = {},
		holdSeconds = 1.5,
		noise = "Drop",
		currency = 40,
		key = true,
	},
	{
		id = "ThirdKey",
		name = "Pry open the box in the attic room",
		room = "ThirdKeyRoom",
		kind = "Hold",
		requires = {},
		requiresItem = "Crowbar",
		holdSeconds = 4,
		noise = "Break",
		currency = 50,
		key = true,
	},
	{
		id = "ClassroomCode",
		name = "Crack the classroom code",
		room = "ClassRoom",
		kind = "Code",
		requires = {},
		holdSeconds = 0,
		noise = "Door",
		currency = 40,
		unlocksDoor = "Button Room - WatchRoom1",
	},
	{
		id = "LaserButton",
		name = "Power the panel and kill the lasers",
		room = "Button Room",
		kind = "Hold",
		requires = {},
		requiresItem = "FuseCoupler",
		holdSeconds = 5,
		noise = "Scripted",
		currency = 50,
	},
	{
		id = "BasementKey",
		name = "Take the key from the basement PC room",
		room = "Basement",
		kind = "Hold",
		requires = {},
		holdSeconds = 2,
		noise = "Drop",
		currency = 60,
		key = true,
	},
	{
		id = "SecretKey",
		name = "Take the key from the laser room",
		room = "SecretKeyRoom",
		kind = "Hold",
		requires = { "LaserButton" },
		holdSeconds = 2,
		noise = "Drop",
		currency = 60,
		key = true,
	},
} :: { Objective }

-- The house puzzles around the objectives.
RoundConfig.Puzzles = {
	-- The classroom code is the answers to two sums on the board, each addend 1..CodeAddendMax.
	CodeAddendMax = 9,
	-- Seconds a player waits after a wrong code, so the keypad cannot be brute-forced.
	CodeRetrySeconds = 3,
	-- Seconds between alarms from one player walking through the laser beams.
	LaserAlarmCooldown = 6,
	-- Seconds the alarm lights flash after the lasers are killed or tripped.
	AlarmFlashSeconds = 8,
}

-- The basement is a separate level under the house, reached through the Deposit Room hatch. Joe
-- cannot path to it, so he takes the hatch too.
RoundConfig.Basement = {
	-- Anything below this height is in the basement.
	DepthY = -50,
	HatchHoldSeconds = 1,
	HatchCooldownSeconds = 3,
	-- Joe follows a player he is hunting through the hatch when he is this close to it.
	JoeFollowRadius = 40,
	-- Seconds between an alarm or a chase reaching the hatch and Joe coming through it.
	JoeFollowDelay = 4,
	-- Seconds Joe spends calm in the basement before he climbs back up.
	JoeReturnCalmSeconds = 12,
}

-- The basement's sliding security doors. They open for anyone nearby, Joe included; a player
-- opening an armed one sets off its alarm.
RoundConfig.SecurityDoors = {
	OpenRadius = 9,
	-- The basement's two storeys are stacked, so a door only opens for someone on its own floor.
	OpenHeight = 8,
	CloseDelay = 1.5,
	SlideSeconds = 0.35,
	SlideDistance = 6.5,
	-- Doors armed at random each round; their alarm light shows red.
	ArmedPerRound = 4,
}

-- The exit is the balcony EXIT door; it unlocks once every key objective is complete.
RoundConfig.Exits = {
	-- Escape zones in the map, tagged "JoeEscape", past the EXIT door.
	Count = 1,
	-- Studs of the exit zone a player must stay inside for EscapeHoldSeconds.
	ZoneRadius = 8,
	-- Exits glow for everyone once unlocked; hiding the ending from teammates is not fun.
	BroadcastWhenUnlocked = true,
}

RoundConfig.Spectate = {
	-- An escaped or caught player spectates living teammates rather than returning to the lobby alone.
	Enabled = true,
	-- Caught players can still ping a position for the living, once per this many seconds.
	PingCooldown = 20,
}

return RoundConfig
