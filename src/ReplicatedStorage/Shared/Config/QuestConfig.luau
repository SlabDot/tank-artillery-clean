--!strict
-- Kinds: Win, Play, Damage, Kill, Shot (filter weapon), DistinctWeapons, Earn (filter source). Rewards: Coins, Medals.
-- Quest ids are saved in profiles, so never rename or reuse one.

export type BoardId = "Daily" | "Beginner"

export type Rewards = { Coins: number?, Medals: number? }

export type Quest = {
	id: string,
	text: string,
	kind: string,
	target: number,
	filter: { [string]: any }?,
	rewards: Rewards,
	skipCost: number?,
}

export type Board = {
	title: string,
	skipCost: number,
	completeAllDiscount: number,
	quests: { Quest },
}

local QuestConfig = {}

QuestConfig.Beginner = {
	title = "BEGINNER QUESTS",
	skipCost = 40,
	completeAllDiscount = 0.8,
	quests = {
		{ id = "b_play1", text = "Play 1 match", kind = "Play", target = 1, rewards = { Coins = 100 } },
		{ id = "b_shots10", text = "Fire 10 shots", kind = "Shot", target = 10, rewards = { Coins = 150 } },
		{ id = "b_win1", text = "Win 1 match", kind = "Win", target = 1, rewards = { Coins = 200 } },
		{ id = "b_damage500", text = "Deal 500 damage", kind = "Damage", target = 500, rewards = { Coins = 300 } },
		{
			id = "b_weapons3",
			text = "Use 3 different weapons",
			kind = "DistinctWeapons",
			target = 3,
			rewards = { Coins = 300 },
		},
		{ id = "b_kill5", text = "Destroy 5 tanks", kind = "Kill", target = 5, rewards = { Coins = 400 } },
		{ id = "b_win3", text = "Win 3 matches", kind = "Win", target = 3, rewards = { Coins = 500, Medals = 10 } },
		{ id = "b_play10", text = "Play 10 matches", kind = "Play", target = 10, rewards = { Coins = 600, Medals = 15 } },
	},
} :: Board

QuestConfig.Daily = {
	title = "DAILY QUESTS",
	skipCost = 25,
	completeAllDiscount = 0.8,
	quests = {
		{ id = "d_play3", text = "Play 3 matches", kind = "Play", target = 3, rewards = { Coins = 150 } },
		{ id = "d_play5", text = "Play 5 matches", kind = "Play", target = 5, rewards = { Coins = 250 } },
		{ id = "d_win1", text = "Win 1 match", kind = "Win", target = 1, rewards = { Coins = 200 } },
		{ id = "d_win3", text = "Win 3 matches", kind = "Win", target = 3, rewards = { Coins = 400, Medals = 5 } },
		{ id = "d_damage300", text = "Deal 300 damage", kind = "Damage", target = 300, rewards = { Coins = 200 } },
		{ id = "d_damage800", text = "Deal 800 damage", kind = "Damage", target = 800, rewards = { Coins = 400 } },
		{ id = "d_kill3", text = "Destroy 3 tanks", kind = "Kill", target = 3, rewards = { Coins = 250 } },
		{ id = "d_kill6", text = "Destroy 6 tanks", kind = "Kill", target = 6, rewards = { Coins = 450, Medals = 5 } },
		{ id = "d_shots25", text = "Fire 25 shots", kind = "Shot", target = 25, rewards = { Coins = 150 } },
		{
			id = "d_weapons4",
			text = "Use 4 different weapons",
			kind = "DistinctWeapons",
			target = 4,
			rewards = { Coins = 250 },
		},
		{
			id = "d_earn1000",
			text = "Earn 1,000 coins in matches",
			kind = "Earn",
			target = 1000,
			filter = { source = "Round" },
			rewards = { Coins = 300 },
		},
	},
} :: Board

QuestConfig.DailyCount = 5
QuestConfig.DaySeconds = 86400

return QuestConfig
