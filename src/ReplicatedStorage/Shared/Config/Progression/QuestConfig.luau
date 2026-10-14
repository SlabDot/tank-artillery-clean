--!strict
-- Kinds: Win, Play, Damage, Kill, Shot (filter weapon), DistinctWeapons, Earn (filter source). Rewards: Medals, or an
-- Item (a CrateConfig.Items id, one of it).
-- Quest ids are saved in profiles, so never rename or reuse one.

export type BoardId = "Daily" | "Beginner"

export type Rewards = { Medals: number?, Item: string? }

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
	-- Medals to swap a quest for another; only the Daily board offers it, and no board sells a quest finished.
	skipCost: number?,
	quests: { Quest },
}

local QuestConfig = {}

QuestConfig.Beginner = {
	title = "BEGINNER QUESTS",
	quests = {
		-- A chain counts only its current quest, so this is the one the first match finishes: the lobby guide has it
		-- claimed, and its Medals buy the guide's Skin Crate.
		{ id = "b_play1", text = "Play 1 match", kind = "Play", target = 1, rewards = { Medals = 150 } },
		{ id = "b_shots10", text = "Fire 10 shots", kind = "Shot", target = 10, rewards = { Medals = 10 } },
		{ id = "b_win1", text = "Win 1 match", kind = "Win", target = 1, rewards = { Medals = 15 } },
		{ id = "b_damage500", text = "Deal 500 damage", kind = "Damage", target = 500, rewards = { Medals = 15 } },
		{
			id = "b_weapons3",
			text = "Use 3 different weapons",
			kind = "DistinctWeapons",
			target = 3,
			rewards = { Medals = 15 },
		},
		{ id = "b_kill5", text = "Destroy 5 tanks", kind = "Kill", target = 5, rewards = { Item = "UniversalCrate" } },
		{ id = "b_win3", text = "Win 3 matches", kind = "Win", target = 3, rewards = { Item = "RareCrate" } },
		{ id = "b_play10", text = "Play 10 matches", kind = "Play", target = 10, rewards = { Item = "EpicCrate" } },
	},
} :: Board

QuestConfig.Daily = {
	title = "DAILY QUESTS",
	skipCost = 30,
	quests = {
		{ id = "d_play3", text = "Play 3 matches", kind = "Play", target = 3, rewards = { Medals = 12 } },
		{ id = "d_play5", text = "Play 5 matches", kind = "Play", target = 5, rewards = { Medals = 20 } },
		{ id = "d_win1", text = "Win 1 match", kind = "Win", target = 1, rewards = { Medals = 12 } },
		{ id = "d_win3", text = "Win 3 matches", kind = "Win", target = 3, rewards = { Item = "RareCrate" } },
		{ id = "d_damage300", text = "Deal 300 damage", kind = "Damage", target = 300, rewards = { Medals = 10 } },
		{ id = "d_damage800", text = "Deal 800 damage", kind = "Damage", target = 800, rewards = { Item = "UniversalCrate" } },
		{ id = "d_kill3", text = "Destroy 3 tanks", kind = "Kill", target = 3, rewards = { Medals = 15 } },
		{ id = "d_kill6", text = "Destroy 6 tanks", kind = "Kill", target = 6, rewards = { Item = "RareCrate" } },
		{ id = "d_shots25", text = "Fire 25 shots", kind = "Shot", target = 25, rewards = { Medals = 10 } },
		{
			id = "d_weapons4",
			text = "Use 4 different weapons",
			kind = "DistinctWeapons",
			target = 4,
			rewards = { Medals = 12 },
		},
		{
			id = "d_earn1000",
			text = "Earn 40 medals in matches",
			kind = "Earn",
			target = 40,
			filter = { source = "Round" },
			rewards = { Medals = 15 },
		},
	},
} :: Board

-- Medals paid instead of an Item reward to an account that may not get random items (daily quests can be swapped with
-- Medals, which are sold for Robux).
QuestConfig.NoRandomMedals = { UniversalCrate = 12, RareCrate = 27, EpicCrate = 60 } :: { [string]: number }

QuestConfig.DailyCount = 5
-- Medals to swap in a fresh set of daily quests once every one of today's is claimed.
QuestConfig.DailyResetCost = 100
QuestConfig.DaySeconds = 86400

return QuestConfig
