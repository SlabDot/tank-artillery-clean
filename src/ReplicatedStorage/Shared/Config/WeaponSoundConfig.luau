--!strict

-- Sound keys are SFXController names. `layer` plays on top of the impact on a weapon's first blast only;
-- `incoming` plays where a shell that drops from the sky starts falling.
export type WeaponSound = {
	fire: string?,
	impact: string?,
	layer: string?,
	incoming: string?,
	firePitch: number?,
	impactPitch: number?,
	volume: number?,
}

local WeaponSoundConfig = {}

WeaponSoundConfig.DefaultFire = "Tank_Shot"
WeaponSoundConfig.DefaultImpact = "Explosion"
WeaponSoundConfig.TankHit = "Tank_Hit"
WeaponSoundConfig.TankKill = "Tank_Kill"
WeaponSoundConfig.ShellWhoosh = "Shell_Whoosh"

-- A shell must fly this long, and still be this high above where it lands, for its whoosh to play.
WeaponSoundConfig.ShellWhooshMinFlight = 2.2
WeaponSoundConfig.ShellWhooshLeadSeconds = 0.9
WeaponSoundConfig.ShellWhooshMinDrop = 12

-- Impact loudness and pitch follow blast radius relative to a Pop Shot blast.
WeaponSoundConfig.ReferenceRadius = 12
WeaponSoundConfig.RadiusVolumeMin = 0.7
WeaponSoundConfig.RadiusVolumeMax = 1.6
WeaponSoundConfig.RadiusPitchMin = 0.8
WeaponSoundConfig.RadiusPitchMax = 1.15

-- Middle sub-blasts are quieter, and one closer than this to the previous impact is skipped. The gap keeps
-- the final blast inside SfxThrottle's live-copy cap, so a long chain always ends on a full boom.
WeaponSoundConfig.SubBlastVolume = 0.55
WeaponSoundConfig.SubBlastGap = 0.4

-- The arena camera sits hundreds of studs back, so world positions are folded into a small space in
-- front of the listener: on-screen sounds stay loud and pan by screen side, off-screen ones fade.
WeaponSoundConfig.EarDepth = 8
WeaponSoundConfig.EarSpread = 9
WeaponSoundConfig.EarReach = 3

local PREMIUM_VOLUME = 1.25

WeaponSoundConfig.Weapons = {
	PopShot = { fire = "Fire_Pop", impact = "Explosion" },
	TripleScoop = { fire = "Fire_Pop", impact = "Blast_Small" },
	TickTock = { fire = "Fire_Pop", impact = "Explosion", layer = "Mine_Beep" },
	KittyLitter = { fire = "Fire_Pop", impact = "Blast_Small", layer = "Pop_Small" },
	DonutDash = { fire = "Fire_Pop", impact = "Explosion" },
	DragonSneeze = { fire = "Flame_Whoosh", impact = "Flame_Whoosh", firePitch = 1.5, impactPitch = 0.8 },
	BubbleTrouble = { fire = "Bubble_Pop", impact = "Blast_Small", layer = "Bubble_Pop" },
	YoYo = { fire = "Fire_Pop", impact = "Blast_Small", layer = "Boing" },
	PopcornParty = { fire = "Fire_Pop", impact = "Blast_Small", layer = "Pop_Small", firePitch = 1.2 },
	SproutScout = { fire = "Fire_Pop", impact = "Dirt_Mound" },
	BloomBoom = { fire = "Fire_Pop", impact = "Blast_Small", layer = "Pop_Small" },
	KnockKnock = { fire = "Fire_Launcher", impact = "Explosion" },
	PorcuPop = { fire = "Fire_Pop", impact = "Blast_Small", layer = "Pierce_Ding" },
	ZippyZipper = { fire = "Fire_Pop", impact = "Blast_Small" },
	PencilPop = { fire = "Fire_Pop", impact = "Blast_Small", firePitch = 1.35, impactPitch = 1.2 },
	GooBoo = { fire = "Fire_Pop", impact = "Blast_Small", layer = "Splat" },
	DirtShark = { fire = "Fire_Pop", impact = "Explosion", layer = "Dirt_Mound" },
	BubblegumBoom = { fire = "Bubble_Pop", impact = "Explosion", layer = "Splat" },
	DuckDrop = { fire = "Fire_Launcher", impact = "Blast_Small", incoming = "Shell_Whoosh" },
	SpringChicken = { fire = "Boing", impact = "Explosion", layer = "Boing" },
	CookieCrumble = { fire = "Fire_Pop", impact = "Blast_Small", layer = "Mine_Beep" },
	UnicornDart = { fire = "Fire_Pop", impact = "Blast_Small", layer = "Pierce_Ding", firePitch = 1.25 },
	PuppyPatrol = { fire = "Fire_Pop", impact = "Explosion" },
	WheelieTrio = { fire = "Fire_Pop", impact = "Blast_Small" },
	StompStack = { fire = "Fire_Pop", impact = "Blast_Small", layer = "Drill" },
	CrayonRain = { fire = "Fire_Pop", impact = "Explosion" },
	ZapBug = { fire = "Fire_Pop", impact = "Blast_Small", layer = "Zap" },
	PiggyPlunge = { fire = "Fire_Pop", impact = "Explosion", layer = "Drill" },
	SpaceSnacks = { fire = "Fire_Launcher", impact = "Blast_Small", incoming = "Shell_Whoosh" },
	SpookySurprise = { fire = "Fire_Pop", impact = "Blast_Big", layer = "Ghost_Wail" },
	SteelStampede = { fire = "Fire_Heavy", impact = "Explosion", impactPitch = 0.9, volume = PREMIUM_VOLUME },
	WarthogRun = {
		fire = "Fire_Heavy",
		impact = "Explosion",
		incoming = "Shell_Whoosh",
		impactPitch = 0.9,
		volume = PREMIUM_VOLUME,
	},
	BunkerBuster = { fire = "Fire_Heavy", impact = "Blast_Big", layer = "Blast_Doom", volume = PREMIUM_VOLUME },
	Doomsday = {
		fire = "Fire_Heavy",
		impact = "Blast_Big",
		layer = "Blast_Doom",
		firePitch = 0.85,
		impactPitch = 0.85,
		volume = PREMIUM_VOLUME,
	},
	Skybreaker = {
		fire = "Fire_Heavy",
		impact = "Blast_Big",
		layer = "Zap",
		incoming = "Shell_Whoosh",
		volume = PREMIUM_VOLUME,
	},
} :: { [string]: WeaponSound }

return WeaponSoundConfig
