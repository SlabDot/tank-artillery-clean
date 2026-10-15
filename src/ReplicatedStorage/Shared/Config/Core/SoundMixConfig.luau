--!strict

-- A clip plays at Levels[name] (or DefaultLevel) x its bus x the caller's scale, capped at MaxClipVolume, inside a
-- SoundGroup at Headroom x Master x Sfx (or Music). Arena calls always use the Arena bus.
export type Bus = "Ui" | "Arena" | "Reward" | "Sticker"
export type Level = { volume: number, bus: Bus? }

local SoundMixConfig = {}

SoundMixConfig.SfxHeadroom = 0.5
SoundMixConfig.MusicHeadroom = 0.16
SoundMixConfig.OceanVolume = 0.12
SoundMixConfig.MaxClipVolume = 1
SoundMixConfig.DefaultLevel = 0.4
SoundMixConfig.DefaultBus = "Ui"

SoundMixConfig.Buses = {
	Ui = 1,
	Arena = 1,
	Reward = 0.8,
	Sticker = 0.7,
} :: { [string]: number }

-- Soft peak limiter on the effects group, so a kill, its death boom and a layer landing together do not clip.
SoundMixConfig.SfxLimiter = {
	Enabled = true,
	Threshold = -12,
	Ratio = 4,
	Attack = 0.005,
	Release = 0.25,
}

-- Music dips under the big booms and comes back over MusicDuckRelease.
SoundMixConfig.MusicDuck = 0.55
SoundMixConfig.MusicDuckHold = 0.6
SoundMixConfig.MusicDuckRelease = 1.2
SoundMixConfig.MusicDuckOn = {
	Blast_Big = true,
	Blast_Doom = true,
	Doom_Boom = true,
	Tank_Kill = true,
	Match_Win = true,
	Match_Lose = true,
}

SoundMixConfig.Levels = {
	ButtonClick = { volume = 0.55 },
	UI_Hover = { volume = 0.3 },
	UI_Open = { volume = 0.35 },
	UI_Close = { volume = 0.3 },
	UI_Pop = { volume = 0.4 },
	Notification = { volume = 0.4 },
	Success = { volume = 0.45 },
	ErrorSound = { volume = 0.4 },
	Weapon_Select = { volume = 0.4 },
	Weapon_ConfirmedSelected = { volume = 0.45 },
	Angle_Adjust = { volume = 0.3 },
	Turn_Start = { volume = 0.5 },
	Timer_Tick = { volume = 0.4 },
	Countdown_Beep = { volume = 0.35 },
	Transition_Close = { volume = 0.4 },
	Transition_Slam = { volume = 0.45 },
	Transition_Open = { volume = 0.4 },

	Claim = { volume = 0.5, bus = "Reward" },
	Prize = { volume = 0.5, bus = "Reward" },
	Collect = { volume = 0.5, bus = "Reward" },
	CoinPickup = { volume = 0.4, bus = "Reward" },
	MoneyLand = { volume = 0.35, bus = "Reward" },
	Chaching = { volume = 0.4, bus = "Reward" },
	Reveal_Chime = { volume = 0.45, bus = "Reward" },
	Reveal_Burst = { volume = 0.55, bus = "Reward" },
	Reveal_Jackpot = { volume = 0.5, bus = "Reward" },
	Reveal_Spin = { volume = 0.45, bus = "Reward" },
	Card_Flip = { volume = 0.5, bus = "Reward" },
	Wheel_Win = { volume = 0.5, bus = "Reward" },
	Match_Win = { volume = 0.5, bus = "Reward" },
	Match_Lose = { volume = 0.45, bus = "Reward" },
	Health_Gain = { volume = 0.4, bus = "Reward" },

	Sticker_EvilLaugh = { volume = 0.5, bus = "Sticker" },
	Sticker_Angry = { volume = 0.5, bus = "Sticker" },
	Sticker_HeartKiss = { volume = 0.5, bus = "Sticker" },
	Sticker_SkullBruh = { volume = 0.5, bus = "Sticker" },
	Sticker_LoudLaugh = { volume = 0.45, bus = "Sticker" },
	Sticker_Sunglasses = { volume = 0.5, bus = "Sticker" },
	Sticker_Crying = { volume = 0.5, bus = "Sticker" },
	Sticker_Sleepy = { volume = 0.5, bus = "Sticker" },
	Sticker_Clown = { volume = 0.5, bus = "Sticker" },
	Sticker_Shocked = { volume = 0.5, bus = "Sticker" },

	Tank_Shot = { volume = 0.4, bus = "Arena" },
	Fire_Pop = { volume = 0.4, bus = "Arena" },
	Fire_Heavy = { volume = 0.4, bus = "Arena" },
	Fire_Launcher = { volume = 0.4, bus = "Arena" },
	Explosion = { volume = 0.45, bus = "Arena" },
	Blast_Small = { volume = 0.45, bus = "Arena" },
	Blast_Big = { volume = 0.4, bus = "Arena" },
	Blast_Doom = { volume = 0.4, bus = "Arena" },
	Doom_Boom = { volume = 0.45, bus = "Arena" },
	Rock_Burst = { volume = 0.45, bus = "Arena" },
	Tank_Kill = { volume = 0.45, bus = "Arena" },
	Tank_Hit = { volume = 0.4, bus = "Arena" },
	-- The engine loop is a quiet recording; at the cue level it was lost under the music.
	Tank_Moving = { volume = 1, bus = "Arena" },
	Shell_Whistle = { volume = 0.25, bus = "Arena" },
	Metal_Clang = { volume = 0.4, bus = "Arena" },
	Jet_Pass = { volume = 0.5, bus = "Arena" },
	Orbital_Whoosh = { volume = 0.45, bus = "Arena" },
	Energy_Surge = { volume = 0.4, bus = "Arena" },
	Flame_Whoosh = { volume = 0.45, bus = "Arena" },
	Shell_Whoosh = { volume = 0.25, bus = "Arena" },
	Boing = { volume = 0.4, bus = "Arena" },
	Bubble_Pop = { volume = 0.4, bus = "Arena" },
	Pop_Small = { volume = 0.45, bus = "Arena" },
	Splat = { volume = 0.45, bus = "Arena" },
	Zap = { volume = 0.35, bus = "Arena" },
	Drill = { volume = 0.3, bus = "Arena" },
	Mine_Beep = { volume = 0.3, bus = "Arena" },
	Pierce_Ding = { volume = 0.3, bus = "Arena" },
	Dirt_Mound = { volume = 0.45, bus = "Arena" },
	Ghost_Wail = { volume = 0.35, bus = "Arena" },
	Animal_Fling = { volume = 0.35, bus = "Arena" },
	Cow_Moo = { volume = 0.35, bus = "Arena" },
	Animal_Cluck = { volume = 0.35, bus = "Arena" },
	Animal_Gobble = { volume = 0.35, bus = "Arena" },
	Animal_Chirp = { volume = 0.35, bus = "Arena" },
	Animal_Growl = { volume = 0.35, bus = "Arena" },
	Animal_Squeak = { volume = 0.35, bus = "Arena" },
} :: { [string]: Level }

-- SfxThrottle: a restart inside Gap is dropped, MaxLive caps copies of one name, and each copy already sounding ducks
-- the next by Duck[n]. A copy counts as live only for its first HoldSeconds: long tails (Blast_Small rings for 3.8 s)
-- must not lock out the next blast. Past CrowdStart live clips of any name, new ones play at CrowdDuck.
SoundMixConfig.Throttle = {
	DefaultGap = 0.06,
	Gap = {
		MoneyLand = 0.13,
		Chaching = 0.12,
		Notification = 0.25,
		ButtonClick = 0.04,
		Angle_Adjust = 0.08,
		UI_Hover = 0.08,
		UI_Pop = 0.05,
		Timer_Tick = 0.1,
	} :: { [string]: number },
	DefaultMaxLive = 4,
	MaxLive = {
		MoneyLand = 3,
		Chaching = 2,
		UI_Hover = 2,
		Tank_Kill = 2,
	} :: { [string]: number },
	Duck = { 1, 0.7, 0.5, 0.4 },
	HoldSeconds = 1,
	CrowdStart = 6,
	CrowdDuck = 0.7,
}

return SoundMixConfig
