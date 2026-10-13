--!strict

local SettingsConfig = require("@game/ReplicatedStorage/Shared/Config/Core/SettingsConfig")

-- Saved player schema. Nothing about an arena or an in-progress match is saved: matches are
-- round-based and their state dies with the round. Add keys only through the schema owner.

return {
	-- 2: Coins (Currency, TotalCurrency) merged into Medals; DataManager migrates older saves.
	SchemaVersion = 3,

	-- { [classId] = true }. Standard is the free starting tank; ClassService equips it on a fresh profile.
	OwnedClasses = { Standard = true },
	EquippedClass = "Standard",
	-- Total XP per class; ProgressionKit.Tracks derives the level from the curve, so a curve
	-- change re-levels everyone without a migration.
	ClassXp = {},

	-- { [cosmeticId] = true }
	OwnedCosmetics = {},
	-- { [slot] = cosmeticId }, slots are "Paint", "Decal", "Trail", "BlastEffect".
	EquippedCosmetics = {},

	Stats = {
		Wins = 0,
		MatchesPlayed = 0,
		Kills = 0,
		Deaths = 0,
		DamageDealt = 0,
		ShotsFired = 0,
		ShotsHit = 0,
		MedalsEarned = 0,
	},

	-- QuestKit saved shape, one table per board. Index is the active quest in a chain;
	-- Progress and Claimed are keyed by tostring(questId). Pending holds rewards whose
	-- system could not grant them yet, retried on join and after each claim.
	Quests = { Index = 1, Progress = {}, Claimed = {}, Pending = {} },
	DailyQuests = { Index = 1, Progress = {}, Claimed = {}, Pending = {} },

	-- Account XP from matches. Shared/Util/PlayerLevel turns it into the level that unlocks weapons.
	Xp = 0,
	TotalXp = 0,
	-- { [tostring(level)] = true } for each level reward claimed by hand from the Level Rewards panel.
	ClaimedLevelRewards = {},
	-- VIP track rewards claimed, by tostring(level) -> true (the gold row on the level road; VIP owners only).
	ClaimedVipRewards = {},
	-- Best stars per Campaign stage id (StageConfig), and "Chest:<chapter id>" = 1 once that chapter's chest is paid.
	CampaignStars = {},
	-- Today's Daily Challenge board: Day (os.time() // 86400), Cleared = { [stage id] = true }, Chest once all paid.
	DailyChallenge = { Day = 0, Cleared = {}, Chest = false },
	-- Premium currency (bought with Robux or earned from rewards) and keys (open reward crates).
	Medals = 0,
	TotalMedals = 0,
	Keys = 0,
	TotalKeys = 0,
	-- { [itemId] = count } for unopened crates, tickets, wheel spins, cards and packs.
	Items = {},
	-- { [skinId] = true } for skins that must be earned or bought; free skins need no entry (SkinConfig).
	OwnedSkins = {},
	EquippedSkin = "Cardboard",
	-- { [explosionId] = true }, same rule as OwnedSkins (ExplosionConfig).
	OwnedExplosions = {},
	EquippedExplosion = "ClassicKaboom",
	-- { [stickerId] = true } for stickers won from crates; free ones need no entry (StickerConfig).
	OwnedStickers = {},
	-- The Supply Drop (SupplyDropConfig): this set's prize item ids, how many are earned and opened, the bar toward
	-- the next one, and the os.time() the recharge ends (0 when not recharging). An empty set is rolled on load.
	-- ShownEarned/ShownPoints: where it stood at the last load, so the lobby can animate a match's gain.
	SupplyDrop = { Prizes = {}, Earned = 0, Opened = 0, Points = 0, LockedUntil = 0, ShownEarned = 0, ShownPoints = 0 },
	-- { ["<Kind>:<id>"] = true } for weapons, skins and explosions whose card has been opened (SeenService); "_" once
	-- the collection owned before this key existed has been marked. Owned and unseen reads as NEW.
	SeenItems = {},
	-- os.time() until which match coin payouts are doubled by a playtime gift.
	CoinBoostUntil = 0,
	-- os.time() until which match account XP is doubled (a crate duplicate's XP boost).
	XpBoostUntil = 0,

	-- { [weaponId] = upgrade level }; a missing weapon is level 1 (WeaponUpgradeConfig).
	WeaponLevels = {},
	-- { [weaponId] = XP }: 1 per point of damage the weapon dealt to an enemy player. Gates upgrades.
	WeaponXp = {},
	-- { [weaponId] = 1..3 } mastery stars (MasteryConfig.Stars); missing = 0.
	WeaponStars = {},
	-- { [weaponId] = { Damage = n, Kills = n } } toward mastery stars (MasteryConfig); shots come from WeaponUses.
	WeaponMastery = {},
	-- { [crateId] = duplicates toward a free pick } (CrateConfig.DupeMeter).
	CrateDupeMeter = {},
	-- Highest collection level whose reward was claimed (CollectionConfig).
	CollectionClaimed = 1,
	-- { [weaponId] = true } for War Crate weapons (WeaponConfig `paid`); level-unlocked weapons need no entry.
	OwnedWeapons = {},
	-- True once the first-join starter crate rolls have been shown.
	StarterRolled = false,
	-- Weapon a Robux upgrade prompt was opened for, so its receipt knows what to level (even after a rejoin).
	PendingWeaponUpgrade = "",
	-- { [weaponId] = shots fired }, for the stats panel's most used weapons.
	WeaponUses = {},
	-- Consecutive won rounds (reset by a loss or draw) and the best run ever.
	WinStreak = 0,
	BestWinStreak = 0,
	-- The streak a loss just ended, restorable with a Streak Save until os.time() passes LostStreakUntil.
	LostStreak = 0,
	LostStreakUntil = 0,
	-- Streak Saves bought on day StreakSavesDay (os.time() // 86400); each one that day costs the next price step.
	StreakSavesToday = 0,
	StreakSavesDay = 0,
	-- Tank Club free draft rerolls used on day ClubRerollsDay (os.time() // 86400).
	ClubRerollsUsed = 0,
	ClubRerollsDay = 0,

	-- Cached only; RankService recomputes the points from its sources on load.
	RankPoints = 0,

	Settings = SettingsConfig.Defaults(),

	GamePasses = {},
	RobuxSpent = 0,
	-- Permanent purchased tiers; 0 = not owned. Multipliers come from Shared.Config.Economy.BoostConfig.
	Boosts = { CurrencyBoost = 0, XPBoost = 0 },

	LastTimeJoined = 0,
	LastTimeLeaved = 0,
	Playtime = 0,
	Visits = 0,

	DailyRewards = { Streak = 0, LastClaimed = 0 },
	PlaytimeRewards = { CurrentRewardIndex = 1, TimePlayedThisSession = 0 },
	StarterPack = { Available = true, Started = false, OfferTime = 0, Remaining = 900, Purchased = false },
	GroupRewardClaimed = false,
	-- Highest Shared.Config.Core.OnboardingFunnel step reached; persisted so each step logs once per lifetime.
	FunnelStep = 0,
}
