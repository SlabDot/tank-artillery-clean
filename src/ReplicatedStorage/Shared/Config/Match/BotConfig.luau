--!strict

local BotConfig = {}

-- Negative so it can never collide with a real account; clients key tanks by userId.
BotConfig.UserId = -1
BotConfig.Name = "Training Bot"
BotConfig.Mode = "Duel"
-- Account level the bot's arsenal is unlocked at.
BotConfig.Level = 5

BotConfig.ThinkSeconds = 1.3
-- Thinking time varies by up to this much either way, so bots never move on a fixed beat.
BotConfig.ThinkJitter = 0.5
-- The barrel sweeps to its aim over this long, relayed like a player's, before the AimSeconds pause.
BotConfig.AimSweepSeconds = 0.6
BotConfig.AimSendGap = 0.1
-- Pause between swinging the barrel and firing, so the human can see the aim.
BotConfig.AimSeconds = 0.35

-- Steepest and flattest barrel the bot tries, in degrees above the horizon toward its target.
BotConfig.AngleLow = 20
BotConfig.AngleHigh = 80
-- A coarse grid first, then RefinePasses rounds around its best at half the step each time: about 58 simulated shots
-- for the aim a 13 x 12 grid gave at 165. A shot landing within GoodEnough studs of the target ends the search.
BotConfig.AngleSteps = 7
BotConfig.PowerSteps = 6
BotConfig.RefinePasses = 2
BotConfig.GoodEnough = 1.5
-- Simulated shots per server frame while thinking, shared by every bot on the server.
BotConfig.PlansPerFrame = 20
-- And at most this many seconds of them per frame, so a slow plan never stalls the server.
BotConfig.PlanBudgetSeconds = 0.003

-- Chance per turn to spend a limited-ammo weapon instead of the default one.
BotConfig.SpecialChance = 0.45

-- Error added after the best shot is found, so the bot is beatable.
BotConfig.AngleJitter = 4
BotConfig.PowerJitter = 6
-- Each shot a bot has fired shrinks its error by this factor, down to ZeroInFloor of it, so a bot walks its shots in
-- and a match against bots ends instead of trading misses.
BotConfig.ZeroIn = 0.85
BotConfig.ZeroInFloor = 0.7

-- The admin /testrange: a duel against a target dummy that never shoots, never ends on its own, and refills every
-- weapon each turn, for trying weapons out. /respawn brings the dummy back, /endtest closes it.
BotConfig.TestRange = {
	Name = "Target Dummy",
	Health = 300,
	Ammo = 9,
	TurnSeconds = 120,
}

export type Style = { id: string, weight: number, aim: number, special: number, target: string, drive: number }

-- The play styles queue and practice bots are dealt at random (stage bots and the first match's rookie keep their
-- own tuning). `aim` scales how far its misses land, `special` is its chance per turn to fire a limited weapon,
-- `target` who it goes after (Nearest, Weakest, Leader = the healthiest, Random) and `drive` its chance to drive
-- before a shot.
BotConfig.Styles = {
	{ id = "Sniper", weight = 1, aim = 0.85, special = 0.25, target = "Nearest", drive = 0.4 },
	{ id = "Bruiser", weight = 1, aim = 1, special = 0.75, target = "Weakest", drive = 0.55 },
	{ id = "Scrapper", weight = 1, aim = 1, special = 0.45, target = "Leader", drive = 0.85 },
	{ id = "Wildcard", weight = 1, aim = 1.4, special = 0.5, target = "Random", drive = 0.7 },
} :: { Style }

-- A miss is planned, not a wobble: the bot aims at the ground up to MissStuds to one side of its target (scaled by
-- its style's aim, the zero-in spread and the comeback factor), so it lands near enough to read as a real try; inside
-- the target's hit radius it is a hit. AimWobble of the old angle/power jitter is still added so the barrel never
-- rests on a perfect number.
BotConfig.MissStuds = 22
BotConfig.AimWobble = 0.25
-- A queue or practice bot's factor on MissStuds (a stage bot's comes from its StageConfig skill), and the least share
-- of the miss distance every miss keeps, so bots land fewer dead-on hits.
BotConfig.Miss = 1.8
BotConfig.MissFloor = 0.3

-- Comeback, for shots at a player only: a factor on the miss distance that drifts each bot turn, by Smoothing of the
-- gap, toward 1 + (the other side's average health share - the player's) * Strength, kept between Min and Max. A
-- player far behind sees bots miss a little wider; one far ahead sees them tighten. Slow, so it never reads as a
-- switch.
BotConfig.Comeback = { Strength = 2, Smoothing = 0.4, Min = 0.85, Max = 2.6 }

-- In free-for-all, at most this share of the other bots aim at the same player (rounded up, at least one).
BotConfig.MaxShareOnOne = 0.5

-- How a queue or practice bot picks among the enemies it may shoot, so bots spread their fire: its style's pick
-- scores Style, whoever last hit it scores Revenge, each other bot already aiming at an enemy takes PerAimer off it, a
-- player takes Player off while a bot is also on offer, and Wander adds up to that much at random. Highest score wins.
-- Stage bots and the first match's rookie keep the plain style pick.
BotConfig.Spread = { Style = 1, Revenge = 0.8, PerAimer = 0.6, Player = 0.4, Wander = 0.5 }

export type EmoteMoment = { Chance: number, Stickers: { string } }

-- Bots send stickers on fitting moments, like players do (never the first match's rookie or the test range dummy).
-- Each moment has its own chance and stickers; one bot sends at most one per Cooldown seconds, DelayMin to DelayMax
-- seconds after the moment. HardHit is the damage that counts as a big hit (dealt or taken); a kill always counts.
-- A shot that hit no enemy by the time the turn moves on (or MissWaitSeconds) is a miss.
BotConfig.Emotes = {
	Cooldown = 30,
	DelayMin = 0.4,
	DelayMax = 1.3,
	HardHit = 30,
	MissWaitSeconds = 20,
	Moments = {
		GoodHit = { Chance = 0.12, Stickers = { "Sticker5", "Sticker6", "Sticker1" } },
		HitHard = { Chance = 0.1, Stickers = { "Sticker2", "Sticker10" } },
		Missed = { Chance = 0.05, Stickers = { "Sticker4", "Sticker9", "Sticker8" } },
		Destroyed = { Chance = 0.25, Stickers = { "Sticker7" } },
		Won = { Chance = 0.35, Stickers = { "Sticker6", "Sticker5", "Sticker3" } },
	} :: { [string]: EmoteMoment },
}

-- A drive before the shot lasts between MinSeconds and MaxSeconds, then the bot settles before aiming. A target no aim
-- can land within BlockedStuds of (a hill in the way) makes it drive toward the target and aim again.
BotConfig.Drive = { MinSeconds = 1, MaxSeconds = 2.4, SettleSeconds = 0.35, BlockedStuds = 30 }

return BotConfig
