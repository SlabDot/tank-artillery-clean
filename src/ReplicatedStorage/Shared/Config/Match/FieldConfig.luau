--!strict
-- Special objects that appear mid-air during a match. A round is every living tank taking one turn.
-- Rules: docs/WEAPONS.md#special-objects. Numbers: docs/BALANCE.md.

-- A key of FieldConfig.Objects: GravityOrb, ReboundBarrier, WarpGates, PowerBubble2, PowerBubble3,
-- WindTunnel, BlastBubble, FrostBubble, RepairOrb, or AirdropCrate (dropped by FieldService, AirdropConfig).
export type Kind = string

export type Spec = {
	name: string,
	-- The short word floating over the object in a match, so players can tell them apart.
	short: string,
	-- No spawn before this round; the weight is the relative pick among eligible kinds (0: never spawns).
	earliest: number,
	weight: number,
	color: Color3,
	collectible: boolean,
	-- Round objects; WindTunnel uses halfWidth/halfHeight instead.
	radius: number?,
	halfWidth: number?,
	halfHeight: number?,
	-- GravityOrb: pull = acceleration x distance, so the pull grows near the core; core swallows shots.
	pull: number?,
	core: number?,
	-- WindTunnel: acceleration while a shot is inside, pointing up, left or right.
	push: number?,
	-- WarpGates: the two gates stand at least this far apart.
	minGap: number?,
	damageMul: number?,
	radiusMul: number?,
	-- FrostBubble: distance per fuel for enemies it damages, on their next turn.
	moveMul: number?,
	-- RepairOrb: fraction of the shooter's max health restored at once.
	healFraction: number?,
}

local AirdropConfig = require("@game/ReplicatedStorage/Shared/Config/Match/AirdropConfig")

local rgb = Color3.fromRGB

local FieldConfig = {}

FieldConfig.FirstRound = 2
FieldConfig.SpawnChance = 0.6
-- A Warp Gate pair counts as one object.
FieldConfig.MaxActive = 3
-- Power bubbles a shell passes through multiply its damage together, up to this.
FieldConfig.MaxBubbleDamage = 3
-- Rounds an object stays: one spawned at the start of round 4 is gone once round 5 has been played.
FieldConfig.Lifetime = 2
-- Damage bubbles never stack: only one (x2 or x3) may be on the field.
FieldConfig.MaxDamageBubbles = 1
-- Only one Warp Gate pair may be on the field at a time.
FieldConfig.MaxWarpGates = 1

FieldConfig.Order = {
	"GravityOrb",
	"ReboundBarrier",
	"WarpGates",
	"PowerBubble2",
	"PowerBubble3",
	"WindTunnel",
	"BlastBubble",
	"FrostBubble",
	"RepairOrb",
} :: { Kind }

FieldConfig.Objects = {
	GravityOrb = {
		name = "Gravity Orb",
		short = "GRAVITY",
		earliest = 4,
		weight = 10,
		color = rgb(120, 70, 220),
		collectible = false,
		radius = 24,
		core = 3,
		pull = 1200,
	},
	ReboundBarrier = {
		name = "Rebound Barrier",
		short = "BOUNCE",
		earliest = 2,
		weight = 18,
		color = rgb(90, 220, 255),
		collectible = false,
		radius = 9,
	},
	WarpGates = {
		name = "Warp Gates",
		short = "WARP",
		earliest = 3,
		weight = 6,
		color = rgb(255, 150, 40),
		collectible = false,
		radius = 6,
		minGap = 70,
	},
	PowerBubble2 = {
		name = "x2 Power",
		short = "2X DMG",
		earliest = 2,
		weight = 20,
		color = rgb(255, 80, 80),
		collectible = true,
		radius = 6,
		damageMul = 2,
	},
	PowerBubble3 = {
		name = "x3 Power",
		short = "3X DMG",
		earliest = 5,
		weight = 3,
		color = rgb(255, 40, 160),
		collectible = true,
		radius = 3,
		damageMul = 3,
	},
	WindTunnel = {
		name = "Wind Tunnel",
		short = "WIND",
		earliest = 3,
		weight = 0,
		color = rgb(200, 240, 255),
		collectible = false,
		halfWidth = 8,
		halfHeight = 22,
		push = 80,
	},
	BlastBubble = {
		name = "Blast Bubble",
		short = "BIG BLAST",
		earliest = 2,
		weight = 10,
		color = rgb(255, 200, 60),
		collectible = true,
		radius = 6,
		radiusMul = 1.25,
	},
	FrostBubble = {
		name = "Frost Bubble",
		short = "FREEZE",
		earliest = 3,
		weight = 8,
		color = rgb(150, 220, 255),
		collectible = true,
		radius = 6,
		moveMul = 0.75,
	},
	RepairOrb = {
		name = "Repair Orb",
		short = "HEAL",
		earliest = 2,
		weight = 7,
		color = rgb(90, 230, 120),
		collectible = true,
		radius = 6,
		healFraction = 0.1,
	},
	-- Never picked like the others (weight 0): FieldService drops these on their own roll (AirdropConfig).
	AirdropCrate = {
		name = "Airdrop Crate",
		short = "AIRDROP",
		earliest = math.huge,
		weight = 0,
		color = rgb(255, 190, 60),
		collectible = true,
		radius = AirdropConfig.Radius,
	},
} :: { [Kind]: Spec }

-- Objects are drawn bigger than their authored effect's size, so they read from the battle camera (ShellShock-style).
FieldConfig.DrawScale = 1.2
-- Studs between the top of a drawn object and its name label.
FieldConfig.LabelGap = 2
-- Every authored object also gets a solid glowing core and a soft halo, this share of its drawn radius, so it always
-- shows: low graphics levels thin its particles out until it flickers.
FieldConfig.Glow = { Core = 0.3, CoreTransparency = 0.15, Halo = 0.75, HaloTransparency = 0.82 }
-- Pickups that fall in from the sky when they appear, from this high, over this long.
FieldConfig.DropIn = { RepairOrb = true } :: { [Kind]: boolean }
FieldConfig.DropHeight = 45
FieldConfig.DropSeconds = 0.7

FieldConfig.Placement = {
	-- Kept off the map edges, and this high above the ground below them.
	EdgeMargin = 24,
	MinAir = 14,
	MaxAir = 50,
	-- Space kept around every tank, and in front of its barrel, and between objects. Nothing hangs straight over a tank.
	TankClearance = 18,
	MuzzleClearance = 16,
	Gap = 10,
	Attempts = 40,
	-- Objects go where shots fly: between the outermost living tanks plus LaneOverhang either side, over a span of at
	-- least MinLane. Of up to Candidates open spots, the one farthest (sideways) from the other objects is taken.
	LaneOverhang = 40,
	MinLane = 160,
	Candidates = 6,
}

return FieldConfig
