--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SettingsConfig = require(ReplicatedStorage.Shared.Config.SettingsConfig)

-- Saved player schema. Nothing about a house or an in-progress match is saved: matches are
-- round-based and their state dies with the round. Add keys only through the schema owner.

return {
	SchemaVersion = 1,

	Currency = 250,
	-- AdjustValue auto-tracks Total<Key> for top-level keys, so this must exist as a number.
	TotalCurrency = 0,

	-- { [classId] = true }. Scavenger is the free starting class; ClassService equips it on a fresh profile.
	OwnedClasses = { Scavenger = true },
	EquippedClass = "Scavenger",
	-- Total XP per class; ProgressionKit.Tracks derives the level from the curve, so a curve
	-- change re-levels everyone without a migration.
	ClassXp = {},

	-- { [cosmeticId] = true }
	OwnedCosmetics = {},
	-- { [slot] = cosmeticId }, slots are "Skin", "Hat", "Trail", "DeathEffect".
	EquippedCosmetics = {},

	-- { [recipeId] = true }. Recipes persist so a returning player keeps what they learned.
	DiscoveredRecipes = {},

	Stats = {
		Wins = 0,
		Escapes = 0,
		Caught = 0,
		ObjectivesCompleted = 0,
		SecretsFound = 0,
		MatchesPlayed = 0,
		CurrencyEarned = 0,
		TimeSurvived = 0,
		MaterialsCollected = 0,
		ItemsCrafted = 0,
		JoeStuns = 0,
		Revives = 0,
	},

	-- { [secretId] = true }; a secret pays its bonus only the first time it is found.
	SecretsFound = {},

	-- QuestKit saved shape, one table per board. Index is the active quest in a chain;
	-- Progress and Claimed are keyed by tostring(questId). Pending holds rewards whose
	-- system could not grant them yet, retried on join and after each claim.
	Quests = { Index = 1, Progress = {}, Claimed = {}, Pending = {} },
	DailyQuests = { Index = 1, Progress = {}, Claimed = {}, Pending = {} },

	-- Cached only; RankService recomputes the points from its sources on load.
	RankPoints = 0,

	Settings = SettingsConfig.Defaults(),
	Tutorial = { Step = 0, Completed = false },

	GamePasses = {},
	RobuxSpent = 0,
	-- Permanent purchased tiers; 0 = not owned. Multipliers come from Shared.Config.BoostConfig.
	Boosts = { CurrencyBoost = 0, XPBoost = 0 },

	LastTimeJoined = 0,
	LastTimeLeaved = 0,
	Playtime = 0,
	Visits = 0,

	DailyRewards = { Streak = 0, LastClaimed = 0 },
	PlaytimeRewards = { CurrentRewardIndex = 1, TimePlayedThisSession = 0 },
	StarterPack = { Available = true, Started = false, OfferTime = 0, Remaining = 900, Purchased = false },
	GroupRewardClaimed = false,
	-- Highest Shared.Config.OnboardingFunnel step reached; persisted so each step logs once per lifetime.
	FunnelStep = 0,
}
