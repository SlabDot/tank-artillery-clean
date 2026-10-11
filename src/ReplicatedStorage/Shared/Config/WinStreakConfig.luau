--!strict
export type Milestone = {
	Streak: number,
	Medals: number,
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
	-- Losing a streak at least MinStreak long offers to restore it for Robux within Seconds.
	Save = {
		MinStreak = 2,
		Seconds = 600,
		Product = "StreakSave",
		Robux = 99,
	},
}

return WinStreakConfig
