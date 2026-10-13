--!strict
-- Free rewards: the daily streak, per-session playtime gifts, the medal rolls behind Pick Any Card
-- and Medal Ball Gacha, and the timed medal boost. Rules and open questions: docs/ECONOMY.md.

export type GrantKind = "Medals" | "Keys" | "Item" | "CoinBoost" | "XpBoost"

export type Grant = {
	kind: GrantKind,
	-- Item id (CrateConfig.Items) for kind "Item".
	id: string?,
	-- Count, medals or keys; seconds for kinds "CoinBoost" and "XpBoost" (timed match payout boosts).
	amount: number,
}

export type Day = { text: string, blurb: string?, grants: { Grant } }

export type Gift = { minutes: number, text: string, grants: { Grant } }

export type CoinRoll = { amount: number, weight: number }

export type LevelReward = { text: string, grants: { Grant }? }

local RewardsConfig = {}

RewardsConfig.Daily = {
	ClaimCooldownSeconds = 24 * 60 * 60,
	-- Not claiming for this long after the last claim restarts the streak at day 1.
	StreakResetSeconds = 48 * 60 * 60,
	Days = {
		{ text = "25 Medals", grants = { { kind = "Medals", amount = 25 } } },
		{ text = "Cardboard Crate", grants = { { kind = "Item", id = "CardboardCrate", amount = 1 } } },
		{ text = "Universal Crate", blurb = "Anything inside!", grants = { { kind = "Item", id = "UniversalCrate", amount = 1 } } },
		{ text = "Wheel Spin", grants = { { kind = "Item", id = "WheelSpin", amount = 1 } } },
		{ text = "Rare Crate", blurb = "Anything inside!", grants = { { kind = "Item", id = "RareCrate", amount = 1 } } },
		{ text = "100 Medals", grants = { { kind = "Medals", amount = 100 } } },
		{ text = "Skin Ticket", blurb = "Free skins!", grants = { { kind = "Item", id = "SkinTicket", amount = 1 } } },
	} :: { Day },
}

-- Minutes of play since joining this server. The list restarts every session.
RewardsConfig.Playtime = {
	{ minutes = 1, text = "3 Medals", grants = { { kind = "Medals", amount = 3 } } },
	{ minutes = 3, text = "Lucky Wheel", grants = { { kind = "Item", id = "LuckyWheel", amount = 1 } } },
	{ minutes = 6, text = "Pick Any Card", grants = { { kind = "Item", id = "PickCardMini", amount = 1 } } },
	{ minutes = 10, text = "Universal Crate", grants = { { kind = "Item", id = "UniversalCrate", amount = 1 } } },
	{ minutes = 15, text = "2x Medals 15 min", grants = { { kind = "CoinBoost", amount = 900 } } },
	{ minutes = 25, text = "Wheel Spin", grants = { { kind = "Item", id = "WheelSpin", amount = 1 } } },
	{ minutes = 40, text = "Rare Crate", grants = { { kind = "Item", id = "RareCrate", amount = 1 } } },
	{ minutes = 60, text = "Effect Crate", grants = { { kind = "Item", id = "ExplosionCrate", amount = 1 } } },
	{ minutes = 75, text = "Medal Ball Gacha", grants = { { kind = "Item", id = "CoinGacha", amount = 1 } } },
	{ minutes = 90, text = "100 Medals", grants = { { kind = "Medals", amount = 100 } } },
} :: { Gift }

RewardsConfig.CoinBoost = {
	Multiplier = 2,
	-- A new boost extends the running one; the total left never exceeds this.
	MaxSeconds = 60 * 60,
}

-- Multiplies match account XP while it runs; stacks like CoinBoost.
RewardsConfig.XpBoost = {
	Multiplier = 2,
	MaxSeconds = 60 * 60,
}

-- Pick Any Card: the server rolls every card, the player's pick only chooses which face is shown.
RewardsConfig.PickCard = {
	Cards = 3,
	Amounts = {
		{ amount = 5, weight = 40 },
		{ amount = 10, weight = 30 },
		{ amount = 15, weight = 18 },
		{ amount = 25, weight = 9 },
		{ amount = 50, weight = 3 },
	} :: { CoinRoll },
}

-- The playtime gift's card: the same pick at a few Medals, since rejoining restarts the gift list.
RewardsConfig.PickCardMini = {
	Cards = 3,
	Amounts = {
		{ amount = 3, weight = 40 },
		{ amount = 5, weight = 30 },
		{ amount = 8, weight = 18 },
		{ amount = 12, weight = 9 },
		{ amount = 25, weight = 3 },
	} :: { CoinRoll },
}

-- Every Pick Any Card item (opener "PickCard") and the rolls behind its cards.
RewardsConfig.PickCards = { PickCard = RewardsConfig.PickCard, PickCardMini = RewardsConfig.PickCardMini }

RewardsConfig.CoinGacha = {
	{ amount = 5, weight = 45 },
	{ amount = 15, weight = 30 },
	{ amount = 25, weight = 17 },
	{ amount = 50, weight = 6 },
	{ amount = 125, weight = 2 },
} :: { CoinRoll }

-- Weapons, skins, effects and fuel unlock from the level itself (WeaponConfig, SkinConfig, ExplosionConfig,
-- TankConfig.FuelBonuses); their rows only name the reward. Grants are paid once, on reaching the level.
local function unlock(text: string): LevelReward
	return { text = text }
end

local function medals(amount: number): LevelReward
	local grant: Grant = { kind = "Medals", amount = amount }
	return { text = `{amount} Medals`, grants = { grant } }
end

local function item(id: string, text: string): LevelReward
	local grant: Grant = { kind = "Item", id = id, amount = 1 }
	return { text = text, grants = { grant } }
end

RewardsConfig.LevelRewards = {
	[1] = unlock("Starting loadout"),
	[2] = item("LevelUpCrate", "Level Up Crate"),
	[3] = item("UniversalCrate", "Universal Crate"),
	[4] = unlock("Bubble Burst effect"),
	[5] = item("UniversalCrate", "Universal Crate"),
	[6] = medals(15),
	[7] = medals(8),
	[8] = item("UniversalCrate", "Universal Crate"),
	[9] = medals(8),
	[10] = unlock("Brick Tank skin"),
	[11] = item("UniversalCrate", "Universal Crate"),
	[12] = unlock("Dragon Sneeze weapon"),
	[13] = item("UniversalCrate", "Universal Crate"),
	[14] = unlock("Frosty Fizzle effect"),
	[15] = medals(8),
	[16] = unlock("Bubble Trouble weapon"),
	[17] = item("UniversalCrate", "Universal Crate"),
	[18] = medals(8),
	[19] = item("UniversalCrate", "Universal Crate"),
	[20] = unlock("Yo-Yo weapon"),
	[21] = medals(8),
	[22] = medals(15),
	[23] = item("UniversalCrate", "Universal Crate"),
	[24] = unlock("Popcorn Party weapon"),
	[25] = item("RareCrate", "Rare Crate"),
	[26] = medals(8),
	[27] = item("ExplosionCrate", "Effect Crate"),
	[28] = unlock("Sprout Scout weapon"),
	[29] = item("UniversalCrate", "Universal Crate"),
	[30] = unlock("+10 maximum fuel"),
	[31] = item("RareCrate", "Rare Crate"),
	[32] = unlock("Bloom Boom weapon"),
	[33] = medals(8),
	[34] = unlock("Slime Splash effect"),
	[35] = item("UniversalCrate", "Universal Crate"),
	[36] = unlock("Knock Knock weapon"),
	[37] = medals(8),
	[38] = medals(40),
	[39] = medals(8),
	[40] = unlock("Porcu-Pop weapon"),
	[41] = item("UniversalCrate", "Universal Crate"),
	[42] = medals(8),
	[43] = item("UniversalCrate", "Universal Crate"),
	[44] = unlock("Zippy Zipper weapon"),
	[45] = medals(8),
	[46] = item("RareCrate", "Rare Crate"),
	[47] = medals(8),
	[48] = unlock("Pencil Pop weapon"),
	[49] = item("UniversalCrate", "Universal Crate"),
	[50] = item("EpicCrate", "Epic Crate"),
	[51] = medals(15),
	[52] = unlock("Goo Boo weapon"),
	[53] = item("UniversalCrate", "Universal Crate"),
	[54] = medals(15),
	[55] = medals(75),
	[56] = unlock("Dirt Shark weapon"),
	[57] = medals(15),
	[58] = item("UniversalCrate", "Universal Crate"),
	[59] = item("UniversalCrate", "Universal Crate"),
	[60] = unlock("Bubblegum Boom weapon"),
	[61] = medals(15),
	[62] = item("RareCrate", "Rare Crate"),
	[63] = medals(15),
	[64] = unlock("Duck Drop weapon"),
	[65] = unlock("+10 maximum fuel"),
	[66] = item("UniversalCrate", "Universal Crate"),
	[67] = item("UniversalCrate", "Universal Crate"),
	[68] = unlock("Spring Chicken weapon"),
	[69] = medals(15),
	[70] = item("UniversalCrate", "Universal Crate"),
	[71] = medals(15),
	[72] = unlock("Cookie Crumble weapon"),
	[73] = medals(15),
	[74] = item("RareCrate", "Rare Crate"),
	[75] = item("EpicCrate", "Epic Crate"),
	[76] = unlock("Unicorn Dart weapon"),
	[77] = medals(30),
	[78] = item("UniversalCrate", "Universal Crate"),
	[79] = medals(15),
	[80] = unlock("Puppy Patrol weapon"),
	[81] = medals(15),
	[82] = item("UniversalCrate", "Universal Crate"),
	[83] = unlock("Wheelie Trio weapon"),
	[84] = medals(15),
	[85] = item("UniversalCrate", "Universal Crate"),
	[86] = unlock("Stomp Stack weapon"),
	[87] = medals(15),
	[88] = medals(15),
	[89] = unlock("Crayon Rain weapon"),
	[90] = medals(15),
	[91] = item("RareCrate", "Rare Crate"),
	[92] = unlock("Zap Bug weapon"),
	[93] = item("UniversalCrate", "Universal Crate"),
	[94] = medals(15),
	[95] = unlock("Piggy Plunge weapon"),
	[96] = item("UniversalCrate", "Universal Crate"),
	[97] = item("EpicCrate", "Epic Crate"),
	[98] = unlock("Space Snacks weapon"),
	[99] = item("LegendaryCrate", "Legendary Crate"),
	[100] = unlock("Spooky Surprise weapon, +10 maximum fuel"),
} :: { [number]: LevelReward }

return RewardsConfig
