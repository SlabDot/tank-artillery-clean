--!strict

-- A named moment of a weapon's effect (a bounce, a split, a pop) that its Fx kit plays with FxSound.Cue.
export type Cue = { sound: string, pitch: number?, volume: number? }

-- Sound keys are SFXController names. `layer` plays on top of the impact on a weapon's first blast only;
-- `incoming` plays where a shell that drops from the sky starts falling; `cues` are the kit's own moments.
export type WeaponSound = {
	fire: string?,
	impact: string?,
	layer: string?,
	incoming: string?,
	firePitch: number?,
	impactPitch: number?,
	volume: number?,
	cues: { [string]: Cue }?,
}

local WeaponSoundConfig = {}

WeaponSoundConfig.DefaultFire = "Tank_Shot"
WeaponSoundConfig.DefaultImpact = "Explosion"
WeaponSoundConfig.TankHit = "Tank_Hit"
WeaponSoundConfig.TankKill = "Tank_Kill"
WeaponSoundConfig.ShellWhistle = "Shell_Whistle"

-- The lead shell of every shot fired from a barrel that flies at least this long carries a quiet whistle whose pitch
-- follows its height: Pitch[1] at launch and landing, Pitch[2] at the top of the arc. It plays the clip's steady
-- stretch between Loop[1] and Loop[2] seconds, wrapped round as needed, and cuts at the landing.
WeaponSoundConfig.ShellWhistleMinFlight = 0.8
WeaponSoundConfig.ShellWhistleLoop = { 3.4, 4.9 }
WeaponSoundConfig.ShellWhistlePitch = { 0.8, 1.3 }

-- Impact loudness and pitch follow blast radius relative to a Pop Shot blast.
WeaponSoundConfig.ReferenceRadius = 12
WeaponSoundConfig.RadiusVolumeMin = 0.7
WeaponSoundConfig.RadiusVolumeMax = 1.25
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

local PREMIUM_VOLUME = 1.1

WeaponSoundConfig.Weapons = {
	PopShot = {
		fire = "Fire_Pop",
		impact = "Explosion",
		cues = {
			Stars = { sound = "Reveal_Chime", pitch = 1.5, volume = 0.35 },
			Twirl = { sound = "Shell_Whoosh", pitch = 1.6, volume = 0.8 },
		},
	},
	TripleScoop = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		cues = {
			Splat = { sound = "Splat", pitch = 1.1, volume = 0.6 },
			Cherry = { sound = "Boing", pitch = 1.9, volume = 0.4 },
		},
	},
	TickTock = {
		fire = "Fire_Pop",
		impact = "Explosion",
		layer = "Mine_Beep",
		cues = {
			Land = { sound = "Boing", pitch = 0.85, volume = 0.6 },
			Tick = { sound = "Timer_Tick", pitch = 1.2, volume = 0.5 },
			Ring = { sound = "Countdown_Beep", pitch = 1.7, volume = 0.35 },
			Sproing = { sound = "Boing", pitch = 1.3, volume = 0.5 },
		},
	},
	KittyLitter = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		layer = "Pop_Small",
		cues = {
			Open = { sound = "Bubble_Pop", pitch = 0.85, volume = 0.7 },
			Patter = { sound = "Pop_Small", pitch = 1.5, volume = 0.35 },
			Mew = { sound = "Animal_Squeak", pitch = 1.5, volume = 0.45 },
		},
	},
	DonutDash = {
		fire = "Fire_Pop",
		impact = "Explosion",
		cues = {
			Land = { sound = "Boing", pitch = 0.75, volume = 0.65 },
			Roll = { sound = "Angle_Adjust", pitch = 0.6, volume = 0.4 },
			Hop = { sound = "Boing", pitch = 1.5, volume = 0.45 },
		},
	},
	DragonSneeze = {
		fire = "Flame_Whoosh",
		impact = "Flame_Whoosh",
		firePitch = 1.5,
		impactPitch = 0.8,
		cues = {
			Inhale = { sound = "Health_Gain", pitch = 0.55, volume = 0.5 },
			Sneeze = { sound = "Splat", pitch = 1.5, volume = 0.65 },
		},
	},
	BubbleTrouble = {
		fire = "Bubble_Pop",
		impact = "Blast_Small",
		layer = "Bubble_Pop",
		cues = {
			Swell = { sound = "Bubble_Pop", pitch = 0.6, volume = 0.6 },
			Arm = { sound = "Mine_Beep", pitch = 1.4, volume = 0.4 },
			Floater = { sound = "Bubble_Pop", pitch = 1.7, volume = 0.35 },
		},
	},
	YoYo = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		layer = "Boing",
		cues = {
			Land = { sound = "Boing", pitch = 1.2, volume = 0.6 },
			Out = { sound = "Shell_Whoosh", pitch = 1.4, volume = 0.7 },
			Back = { sound = "Shell_Whoosh", pitch = 1.15, volume = 0.7 },
			Whirr = { sound = "Angle_Adjust", pitch = 1.4, volume = 0.5 },
			Hit = { sound = "Pierce_Ding", pitch = 1.3, volume = 0.8 },
			Twinkle = { sound = "Reveal_Chime", pitch = 1.6, volume = 0.45 },
		},
	},
	PopcornParty = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		layer = "Pop_Small",
		firePitch = 1.2,
		cues = {
			Launch = { sound = "Fire_Pop", pitch = 1.5, volume = 0.4 },
			Pop = { sound = "Pop_Small", pitch = 1.25, volume = 0.7 },
		},
	},
	SproutScout = {
		fire = "Fire_Pop",
		impact = "Dirt_Mound",
		cues = {
			Plant = { sound = "Tank_Hit", pitch = 1.3, volume = 0.5 },
			Grow = { sound = "Health_Gain", pitch = 1.1, volume = 0.5 },
			Tada = { sound = "UI_Pop", pitch = 1.15, volume = 0.7 },
		},
	},
	BloomBoom = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		layer = "Pop_Small",
		cues = {
			Open = { sound = "Reveal_Chime", pitch = 1.2, volume = 0.6 },
			Launch = { sound = "Pop_Small", pitch = 1.3, volume = 0.6 },
			Bud = { sound = "Pop_Small", pitch = 1.7, volume = 0.45 },
		},
	},
	KnockKnock = {
		fire = "Fire_Launcher",
		impact = "Explosion",
		cues = {
			Knock = { sound = "Tank_Hit", pitch = 0.8, volume = 0.9 },
			Push = { sound = "Shell_Whoosh", pitch = 1.4, volume = 0.7 },
		},
	},
	PorcuPop = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		layer = "Pierce_Ding",
		cues = {
			Open = { sound = "Bubble_Pop", pitch = 0.8, volume = 0.7 },
			Quills = { sound = "Shell_Whoosh", pitch = 1.8, volume = 0.5 },
			Twang = { sound = "Boing", pitch = 1.9, volume = 0.3 },
		},
	},
	ZippyZipper = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		cues = {
			Tooth = { sound = "Timer_Tick", pitch = 1.7, volume = 0.55 },
			Zip = { sound = "Angle_Adjust", pitch = 1.8, volume = 0.45 },
		},
	},
	PencilPop = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		firePitch = 1.35,
		impactPitch = 1.2,
		cues = {
			Ding = { sound = "Pierce_Ding", pitch = 1.7, volume = 0.5 },
			Scratch = { sound = "Drill", pitch = 2, volume = 0.25 },
			Erase = { sound = "Drill", pitch = 2.4, volume = 0.2 },
		},
	},
	GooBoo = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		layer = "Splat",
		cues = {
			Squelch = { sound = "Splat", pitch = 0.8, volume = 0.7 },
			Pulse = { sound = "Weapon_Select", pitch = 0.8, volume = 0.45 },
			Boo = { sound = "Ghost_Wail", pitch = 1.7, volume = 0.35 },
		},
	},
	DirtShark = {
		fire = "Fire_Pop",
		impact = "Explosion",
		layer = "Dirt_Mound",
		cues = {
			Dive = { sound = "Dirt_Mound", pitch = 1.2, volume = 0.7 },
			Swim = { sound = "Drill", pitch = 0.55, volume = 0.35 },
			Leap = { sound = "Splat", pitch = 0.7, volume = 0.7 },
		},
	},
	BubblegumBoom = {
		fire = "Bubble_Pop",
		impact = "Explosion",
		layer = "Splat",
		cues = {
			Inflate = { sound = "Bubble_Pop", pitch = 0.55, volume = 0.7 },
			Pull = { sound = "Boing", pitch = 0.6, volume = 0.6 },
			Snap = { sound = "Boing", pitch = 1.6, volume = 0.7 },
		},
	},
	DuckDrop = {
		fire = "Fire_Launcher",
		impact = "Blast_Small",
		incoming = "Shell_Whoosh",
		cues = {
			Marker = { sound = "UI_Pop", pitch = 0.9, volume = 0.7 },
			Target = { sound = "Weapon_Select", pitch = 1.3, volume = 0.35 },
			Chute = { sound = "Bubble_Pop", pitch = 0.6, volume = 0.45 },
			Flap = { sound = "Card_Flip", pitch = 1.3, volume = 0.35 },
			Squeak = { sound = "Animal_Squeak", pitch = 1.1, volume = 0.6 },
		},
	},
	SpringChicken = {
		fire = "Boing",
		impact = "Explosion",
		layer = "Boing",
		cues = {
			Bounce = { sound = "Boing", pitch = 1.1 },
			Cluck = { sound = "Animal_Cluck", pitch = 1.1, volume = 0.6 },
			Squawk = { sound = "Animal_Cluck", pitch = 1.35, volume = 0.6 },
		},
	},
	CookieCrumble = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		layer = "Mine_Beep",
		cues = {
			Crack = { sound = "Pop_Small", pitch = 0.75, volume = 0.8 },
			Land = { sound = "Tank_Hit", pitch = 1.6, volume = 0.35 },
			Blink = { sound = "Mine_Beep", pitch = 1.3, volume = 0.3 },
		},
	},
	UnicornDart = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		layer = "Pierce_Ding",
		firePitch = 1.25,
		cues = {
			Pierce = { sound = "Reveal_Chime", pitch = 1.1, volume = 0.6 },
			Vanish = { sound = "Reveal_Chime", pitch = 0.8, volume = 0.35 },
		},
	},
	PuppyPatrol = {
		fire = "Fire_Pop",
		impact = "Explosion",
		cues = {
			Sniff = { sound = "Weapon_Select", pitch = 1.3, volume = 0.6 },
			Bone = { sound = "Pop_Small", pitch = 1.4, volume = 0.5 },
		},
	},
	WheelieTrio = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		cues = {
			Open = { sound = "Pop_Small", pitch = 0.9, volume = 0.8 },
			Rev = { sound = "Angle_Adjust", pitch = 1.3, volume = 0.6 },
			Hubcap = { sound = "Metal_Clang", pitch = 1.9, volume = 0.3 },
		},
	},
	StompStack = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		layer = "Drill",
		cues = { Stomp = { sound = "Tank_Hit", pitch = 0.7, volume = 0.75 } },
	},
	CrayonRain = {
		fire = "Fire_Pop",
		impact = "Explosion",
		cues = {
			Scribble = { sound = "Health_Gain", pitch = 1.3, volume = 0.6 },
			Whistle = { sound = "Shell_Whoosh", pitch = 1.6, volume = 0.4 },
		},
	},
	ZapBug = {
		fire = "Fire_Pop",
		impact = "Blast_Small",
		layer = "Zap",
		cues = {
			Crackle = { sound = "Zap", pitch = 1.5, volume = 0.45 },
			Chain = { sound = "Zap", pitch = 1.35, volume = 0.8 },
			Fizzle = { sound = "Zap", pitch = 0.55, volume = 0.4 },
			Buzz = { sound = "Zap", pitch = 2.2, volume = 0.18 },
		},
	},
	PiggyPlunge = {
		fire = "Fire_Pop",
		impact = "Explosion",
		layer = "Drill",
		cues = {
			Dive = { sound = "Dirt_Mound", pitch = 1.3, volume = 0.6 },
			Drill = { sound = "Drill", pitch = 1.15, volume = 0.45 },
			Coins = { sound = "CoinPickup", pitch = 1.1, volume = 0.6 },
		},
	},
	SpaceSnacks = {
		fire = "Fire_Launcher",
		impact = "Blast_Small",
		incoming = "Shell_Whoosh",
		cues = {
			Strip = { sound = "Mine_Beep", pitch = 1.2, volume = 0.5 },
			Crunch = { sound = "Pop_Small", pitch = 1.3, volume = 0.45 },
			Jelly = { sound = "Bubble_Pop", pitch = 1.3, volume = 0.4 },
		},
	},
	SpookySurprise = {
		fire = "Fire_Pop",
		impact = "Blast_Big",
		layer = "Ghost_Wail",
		cues = {
			Open = { sound = "Reveal_Burst", pitch = 0.7, volume = 0.6 },
			Wail = { sound = "Ghost_Wail", pitch = 1.1, volume = 0.75 },
			Chime = { sound = "Reveal_Chime", pitch = 0.85, volume = 0.6 },
		},
	},
	Variety = {
		fire = "Fire_Pop",
		impact = "Explosion",
		layer = "Splat",
		cues = {
			Snap = { sound = "Card_Flip", pitch = 0.7, volume = 0.8 },
			Bite = { sound = "Metal_Clang", pitch = 1.5, volume = 0.6 },
			Bounce = { sound = "Boing", pitch = 1.2, volume = 0.8 },
			Cheer = { sound = "Reveal_Chime", pitch = 1.4, volume = 0.35 },
			Splat = { sound = "Splat", pitch = 1.2, volume = 0.5 },
			Pop = { sound = "Bubble_Pop", pitch = 1.3, volume = 0.45 },
			Drip = { sound = "Bubble_Pop", pitch = 1.7, volume = 0.25 },
			Land = { sound = "Boing", pitch = 0.7, volume = 0.6 },
			Charge = { sound = "Dirt_Mound", pitch = 0.8, volume = 0.5 },
			Thump = { sound = "Rock_Burst", pitch = 0.8, volume = 0.8 },
			Clang = { sound = "Metal_Clang", pitch = 0.7, volume = 0.4 },
			Ram = { sound = "Tank_Hit", pitch = 0.8, volume = 0.8 },
			Party = { sound = "Reveal_Burst", pitch = 1.15, volume = 0.6 },
			Confetti = { sound = "Pop_Small", pitch = 1.3, volume = 0.6 },
		},
	},
	SteelStampede = {
		fire = "Fire_Heavy",
		impact = "Explosion",
		impactPitch = 0.9,
		volume = PREMIUM_VOLUME,
		cues = {
			Open = { sound = "Metal_Clang", pitch = 0.9, volume = 0.9 },
			Charge = { sound = "Dirt_Mound", pitch = 0.7, volume = 0.8 },
			Hoof = { sound = "Dirt_Mound", pitch = 0.6, volume = 0.3 },
		},
	},
	WarthogRun = {
		fire = "Fire_Launcher",
		impact = "Explosion",
		incoming = "Shell_Whoosh",
		impactPitch = 0.9,
		volume = PREMIUM_VOLUME,
		cues = {
			Lock = { sound = "Countdown_Beep", pitch = 1.5, volume = 0.4 },
			Flare = { sound = "Flame_Whoosh", pitch = 1.4, volume = 0.5 },
			Flyby = { sound = "Jet_Pass", volume = 1 },
			Release = { sound = "Fire_Launcher", pitch = 0.9, volume = 0.5 },
			Guns = { sound = "Fire_Pop", pitch = 2.2, volume = 0.3 },
		},
	},
	BunkerBuster = {
		fire = "Fire_Heavy",
		impact = "Blast_Big",
		layer = "Blast_Doom",
		volume = PREMIUM_VOLUME,
		cues = {
			Drill = { sound = "Drill", pitch = 0.8, volume = 0.9 },
			Rumble = { sound = "Blast_Small", pitch = 0.6, volume = 0.6 },
			Erupt = { sound = "Rock_Burst", volume = 0.9 },
			Rocks = { sound = "Dirt_Mound", pitch = 1.4, volume = 0.45 },
		},
	},
	Doomsday = {
		fire = "Fire_Heavy",
		impact = "Blast_Big",
		layer = "Doom_Boom",
		firePitch = 0.85,
		impactPitch = 0.85,
		volume = PREMIUM_VOLUME,
		cues = {
			Beep = { sound = "Mine_Beep", pitch = 0.8, volume = 0.5 },
			Fall = { sound = "Shell_Whoosh", pitch = 0.7, volume = 0.9 },
			-- The nuke is layered from existing sounds: a deep boom, a low body, the debris rumble, a distant aftershock.
			Boom = { sound = "Blast_Doom", pitch = 0.7, volume = 1.6 },
			Body = { sound = "Explosion", pitch = 0.55, volume = 1.3 },
			Rumble = { sound = "Rock_Burst", pitch = 0.6, volume = 1.2 },
			Aftershock = { sound = "Blast_Small", pitch = 0.45, volume = 0.9 },
		},
	},
	Skybreaker = {
		fire = "Fire_Heavy",
		impact = "Blast_Big",
		layer = "Zap",
		incoming = "Shell_Whoosh",
		volume = PREMIUM_VOLUME,
		cues = {
			Charge = { sound = "Energy_Surge", volume = 0.8 },
			Arrive = { sound = "Orbital_Whoosh", pitch = 0.8, volume = 0.8 },
			Beam = { sound = "Zap", pitch = 0.55, volume = 0.8 },
			Ping = { sound = "Mine_Beep", pitch = 1.7, volume = 0.25 },
		},
	},
} :: { [string]: WeaponSound }

return WeaponSoundConfig
