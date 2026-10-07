--!strict

export type Award = {
	stat: string,
	title: string,
	icon: string,
	min: number,
	detail: string,
}

local QuipConfig = {}

QuipConfig.Bubble = {
	HoldSeconds = 2.6,
	PopSeconds = 0.25,
	FadeSeconds = 0.2,
	-- Used only until the tank's tag has been laid out; after that the bubble sits TagGap pixels above the tag.
	StudsOffsetY = 10,
	TagGap = 6,
	Width = 220,
	Height = 64,
	MaxTextSize = 22,
	TankCooldownSeconds = 4,
	GlobalCooldownSeconds = 1.2,
}

QuipConfig.Feed = {
	Y = 140,
	Width = 640,
	Height = 50,
	TextSize = 30,
	HoldSeconds = 3.2,
	FadeSeconds = 0.35,
	MaxVisible = 3,
}

QuipConfig.Thresholds = {
	BigHitFraction = 0.4,
	TinyHealthFraction = 0.15,
	LowFuelFraction = 0.2,
	StrongWindFraction = 0.7,
	FarMissStuds = 60,
}

QuipConfig.Chances = {
	Hit = 0.6,
	BigHit = 1,
	Scratch = 1,
	LastWords = 1,
	SelfHit = 1,
	OffMap = 0.8,
	FarMiss = 0.5,
	Gloat = 0.3,
	TurnTaunt = 0.25,
	StrongWind = 0.6,
	LowFuel = 0.7,
	NoFuel = 0.8,
}

QuipConfig.Lines = {
	Hit = {
		"Ow!",
		"My paint job!",
		"Hey! I just washed this!",
		"Rude.",
		"That tickled. Mostly.",
		"Not the treads!",
		"I felt that in my bolts.",
		"Okay, that one stung.",
	},
	BigHit = {
		"WHAT WAS THAT?!",
		"My warranty!!",
		"I can see my engine from here!",
		"Mommy?",
		"That's gonna leave a dent. A big one.",
	},
	Scratch = {
		"'Tis but a scratch!",
		"I'm fine. Totally fine.",
		"Held together by hope and tape.",
		"Still here! Barely!",
		"One more and I'm a toaster.",
	},
	LastWords = {
		"Tell my turret I loved it...",
		"I regret nothing!",
		"Avenge meeee!",
		"Worth it.",
		"Is this... a respawn?",
		"Blub.",
		"I had one day left before retirement!",
	},
	SelfHit = {
		"...I meant to do that.",
		"Nobody saw that, right?",
		"Friendly fire. Very friendly.",
		"Instructions unclear.",
		"Physics is a scam.",
	},
	OffMap = {
		"Bye bye shell!",
		"Say hi to the moon for me!",
		"That one's going to orbit.",
		"Lost to the void.",
		"Somebody else's problem now.",
	},
	FarMiss = {
		"Nailed it. Probably.",
		"That was a warning shot.",
		"I was aiming for the dirt. Obviously.",
		"The wind did it!",
		"Close enough!",
		"The ground had it coming.",
	},
	Gloat = {
		"Boom! Headshot!",
		"Special delivery!",
		"Sorry not sorry!",
		"Did that hurt?",
		"Aim: perfect. Me: humble.",
	},
	TurnTaunt = {
		"My turn. Hide.",
		"Calculating... carry the one...",
		"Everybody duck!",
		"Watch and learn.",
		"I've got a good feeling about this.",
		"Eeny, meeny, miny... you.",
	},
	StrongWind = {
		"Who turned on the fan?!",
		"This wind is personal.",
		"Hold onto your helmets!",
		"Great. A hurricane. Great.",
	},
	LowFuel = {
		"Running on fumes here...",
		"Does anyone have a gas can?",
		"My tank is thirsty.",
		"Just a little further...",
	},
	NoFuel = {
		"Out of gas. This is my home now.",
		"I live here now.",
		"Push me? Anyone?",
	},
}

QuipConfig.FeedLines = {
	Kill = {
		"{a} yeeted {b}",
		"{a} turned {b} into modern art",
		"{a} sent {b} to the scrapyard",
		"{a} gave {b} a free airshow",
		"{a} rearranged {b}'s face plate",
		"{a} delivered a hot pizza to {b}",
		"{a} made {b} a crater resident",
		"{a} unscrewed {b}",
		"{b} got bonked by {a}",
		"{a} recycled {b}",
	},
	SelfKill = {
		"{a} played themselves",
		"{a} forgot which end is the dangerous one",
		"{a} rage-quit the laws of physics",
		"{a} scored an own goal",
		"{a} achieved self-destruction",
	},
	TeamKill = {
		"{a} betrayed {b}. Awkward.",
		"{a} and {b} need to talk",
		"{a} mistook {b} for a target",
	},
}

QuipConfig.Awards = {
	Max = 3,
	Empty = "No awards. Suspiciously competent.",
	List = {
		{ stat = "selfDamage", title = "Self-Destruct Enthusiast", icon = "🤦", min = 1, detail = "%d damage to self" },
		{ stat = "farMisses", title = "Worst Aim", icon = "🙈", min = 2, detail = "%d wild misses" },
		{ stat = "offMap", title = "Space Program", icon = "🚀", min = 1, detail = "%d shells launched into orbit" },
		{ stat = "craters", title = "Most Craters Dug", icon = "⛏️", min = 3, detail = "%d holes dug" },
		{ stat = "damageTaken", title = "Human Punching Bag", icon = "🥊", min = 1, detail = "%d damage absorbed" },
		{ stat = "biggestHit", title = "Biggest Bonk", icon = "🔨", min = 1, detail = "%d damage in one shot" },
	} :: { Award },
}

return QuipConfig
