--!strict
export type Milestone = {
	Streak: number,
	Medals: number,
}

-- One restore price: Medals, or Robux through its developer product (a DevProducts.Pending key).
export type SaveStep = {
	Medals: number,
	Robux: number,
	Product: string,
}

local WinStreakConfig = {
	BoardSize = 25,
	RefreshSeconds = 120,
	SaveSeconds = 60,
	StoreName = "Leaderboard",
	StoreScope = "BestWinStreak_v1",
	PodiumSize = 3,
	Milestones = {
		{ Streak = 3, Medals = 25 },
		{ Streak = 5, Medals = 60 },
		{ Streak = 10, Medals = 150 },
	} :: { Milestone },
	-- Losing a streak at least MinStreak long offers to restore it, for Medals or Robux, within Seconds. Each
	-- restore bought that day costs the next step (the last one repeats); the day's count resets at midnight UTC.
	-- Medals run from half a won round's pay (about 12) up to ten rounds'.
	Save = {
		MinStreak = 2,
		Seconds = 600,
		Steps = {
			{ Medals = 6, Robux = 29, Product = "StreakSave29" },
			{ Medals = 24, Robux = 49, Product = "StreakSave49" },
			{ Medals = 36, Robux = 79, Product = "StreakSave79" },
			{ Medals = 60, Robux = 99, Product = "StreakSave" },
			{ Medals = 120, Robux = 149, Product = "StreakSave149" },
		} :: { SaveStep },
	},
}

return WinStreakConfig
