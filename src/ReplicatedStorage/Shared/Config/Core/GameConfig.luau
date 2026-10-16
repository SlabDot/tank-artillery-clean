--!strict
local GameConfig = {}

-- Medals are the only currency. Saves from before the merge convert their Coins at this rate.
GameConfig.CoinsPerMedal = 100

-- Medals for a round, settled once at its end by RewardService: the highest row whose `turns`
-- the player reached. There is no passive income.
GameConfig.Payouts = {
	ByTurns = {
		{ turns = 1, medals = 3 },
		{ turns = 3, medals = 5 },
		{ turns = 5, medals = 8 },
	} :: { { turns: number, medals: number } },
	-- Medals on top for the winner, or for every player on the winning team.
	WinBonus = 4,
	-- Medals for playing well, on top: one per DamagePerMedal damage dealt to enemies and one per kill, at most
	-- PerformanceCap a match, so longer matches pay more without any one being farmed.
	DamagePerMedal = 50,
	PerKill = 1,
	PerformanceCap = 6,
	-- Roblox Premium members' match Medals are multiplied by this, on top of every other boost.
	PremiumMultiplier = 1.1,
	-- A player who left or was dropped keeps only this fraction of what they earned.
	LeftMultiplier = 0.25,
}

-- Account-level XP, granted to the tank the player used.
GameConfig.Experience = {
	PerRound = 40,
	PerWin = 120,
	PerKill = 30,
}

-- Account XP (Shared/Util/PlayerLevel over LevelConfig), paid by RewardService at the end of a match.
-- No purchased multiplier touches it, because the account level unlocks weapons.
GameConfig.AccountXp = {
	Participation = 30,
	PerDamage = 0.2,
	DamageCap = 250,
	PerKill = 20,
	Win = 60,
	LeftMultiplier = 0.25,
}

-- Rank is a ladder over lifetime stats: points = sum of stat * weight, placed on Thresholds.
-- Rank n is reached at Thresholds[n]; the first entry must be 0.
GameConfig.Rank = {
	Thresholds = { 0, 300, 900, 2000, 4000, 7000, 11000, 17000, 25000, 36000 },
	PointsPerStat = {
		MatchesPlayed = 10,
		Wins = 60,
		Kills = 25,
	},
}

-- Roblox badge ids for this universe; id 0 skips the award. `stat` is a ProfileTemplate.Stats counter.
GameConfig.Badges = {
	FirstWin = { id = 0, stat = "Wins", atLeast = 1 },
	Wins25 = { id = 0, stat = "Wins", atLeast = 25 },
	Kills50 = { id = 0, stat = "Kills", atLeast = 50 },
	Matches100 = { id = 0, stat = "MatchesPlayed", atLeast = 100 },
}

-- Who can run chat commands (CommandService) and open the admin panel. AllowInStudio lets
-- anyone use them in Studio; live servers allow only these. Prefer UserIds: names can change.
GameConfig.Admins = {
	AllowInStudio = true,
	UserIds = { 158174020, 7425117907 } :: { number },
	Names = {} :: { string },
}

-- Weapon testers: only these chat commands, and only on their own save (CommandService). /map pins the map for the
-- whole server until /map random.
GameConfig.Testers = {
	UserIds = { 1630734506 } :: { number },
	Commands = {
		"help",
		"reset",
		"wipe",
		"unlockweapons",
		"lockweapons",
		"unlockskins",
		"weapons",
		"xp",
		"level",
		"testrange",
		"respawn",
		"endtest",
		"maps",
		"map",
	} :: { string },
}

-- Players who get a permanent Highlight (AdminHighlightService). Separate from Admins on
-- purpose: being an admin does not glow, and glowing grants no commands.
GameConfig.HighlightedUserIds = {} :: { number }

GameConfig.Debug = {
	-- Players get effectively unlimited Medals and spends are free. Keep off for live.
	UnlimitedMoney = false,
	Sound = false,
	-- Skips the lobby on every server, live included: loaded players are queued as soon as the queue is open.
	AutoPlay = false,
}

GameConfig.Leaderboards = {
	-- OrderedDataStore categories; the key is also the ProfileTemplate.Stats counter.
	Categories = { "Wins", "Kills", "MatchesPlayed", "MedalsEarned" },
	TopCount = 50,
	RefreshSeconds = 120,
}

GameConfig.Monetization = {
	-- A Robux prompt for a product with no id (0) grants it free instead of "Coming soon".
	-- Real ids always prompt. Keep off for live.
	FakePurchases = false,
}

GameConfig.Data = {
	StoreName = "TankGame_v1",
	AutosaveSeconds = 120,
	StudioSaveDisabled = false, -- set true to skip DataStore writes while testing in Studio
}

return GameConfig
