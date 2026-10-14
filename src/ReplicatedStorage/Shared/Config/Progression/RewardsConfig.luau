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

-- `tier` (Common..Mythic, as WeaponConfig.Rarities) paints the gift's name in that tier's gradient.
export type Gift = { minutes: number, text: string, tier: string?, grants: { Grant } }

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
	{ minutes = 1, text = "3 Medals", tier = "Common", grants = { { kind = "Medals", amount = 3 } } },
	{ minutes = 5, text = "Lucky Wheel", tier = "Rare", grants = { { kind = "Item", id = "LuckyWheel", amount = 1 } } },
	{
		minutes = 10,
		text = "Pick Any Card",
		tier = "Rare",
		grants = { { kind = "Item", id = "PickCardMini", amount = 1 } },
	},
	{ minutes = 15, text = "2x Medals 15 min", tier = "Uncommon", grants = { { kind = "CoinBoost", amount = 900 } } },
	{
		minutes = 20,
		text = "Universal Crate",
		tier = "Uncommon",
		grants = { { kind = "Item", id = "UniversalCrate", amount = 1 } },
	},
	{ minutes = 30, text = "Wheel Spin", tier = "Rare", grants = { { kind = "Item", id = "WheelSpin", amount = 1 } } },
	{ minutes = 40, text = "Rare Crate", tier = "Rare", grants = { { kind = "Item", id = "RareCrate", amount = 1 } } },
	{
		minutes = 60,
		text = "Effect Crate",
		tier = "Epic",
		grants = { { kind = "Item", id = "ExplosionCrate", amount = 1 } },
	},
	{
		minutes = 75,
		text = "Medal Ball Gacha",
		tier = "Epic",
		grants = { { kind = "Item", id = "CoinGacha", amount = 1 } },
	},
	{ minutes = 90, text = "100 Medals", tier = "Legendary", grants = { { kind = "Medals", amount = 100 } } },
	{ minutes = 105, text = "2x Medals 30 min", tier = "Rare", grants = { { kind = "CoinBoost", amount = 1800 } } },
	{
		minutes = 180,
		text = "Epic Crate",
		tier = "Legendary",
		grants = { { kind = "Item", id = "EpicCrate", amount = 1 } },
	},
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

-- Pick Any Card: the server rolls every card, the player's pick only chooses which face is shown. At least BigCards
-- of each hand come from the upper half of Amounts (by amount), so a big prize is often on the table; the hand is then
-- shuffled, so the picked card is any of them with equal chance.
RewardsConfig.PickCard = {
	Cards = 3,
	BigCards = 1,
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
	BigCards = 1,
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
	{ amount = 25, weight = 50 },
	{ amount = 40, weight = 30 },
	{ amount = 60, weight = 14 },
	{ amount = 100, weight = 5 },
	{ amount = 200, weight = 1 },
} :: { CoinRoll }

-- Weapons, skins, effects and fuel unlock from the level itself (WeaponConfig, SkinConfig, ExplosionConfig,
-- TankConfig.FuelBonuses); their rows only name the reward. Grants are paid once, on reaching the level.
local function unlock(text: string): LevelReward
	return { text = text }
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
	[5] = item("PickCard", "Pick Any Card"),
	[6] = item("UniversalCrate", "Universal Crate"),
	[7] = item("WheelSpin", "Wheel Spin"),
	[8] = item("RareCrate", "Rare Crate"),
	[9] = item("UniversalCrate", "Universal Crate"),
	[10] = unlock("Brick Tank skin"),
	[11] = item("UniversalCrate", "Universal Crate"),
	[12] = unlock("Dragon Sneeze weapon"),
	[13] = item("UniversalCrate", "Universal Crate"),
	[14] = unlock("Frosty Fizzle effect"),
	[15] = item("UniversalCrate", "Universal Crate"),
	[16] = unlock("Bubble Trouble weapon"),
	[17] = item("UniversalCrate", "Universal Crate"),
	[18] = item("UniversalCrate", "Universal Crate"),
	[19] = item("UniversalCrate", "Universal Crate"),
	[20] = item("UniversalCrate", "Universal Crate"),
	[21] = item("UniversalCrate", "Universal Crate"),
	[22] = item("UniversalCrate", "Universal Crate"),
	[23] = item("UniversalCrate", "Universal Crate"),
	[24] = unlock("Popcorn Party weapon"),
	[25] = item("RareCrate", "Rare Crate"),
	[26] = item("UniversalCrate", "Universal Crate"),
	[27] = item("ExplosionCrate", "Effect Crate"),
	[28] = unlock("Sprout Scout weapon"),
	[29] = item("UniversalCrate", "Universal Crate"),
	[30] = unlock("+10 maximum fuel"),
	[31] = item("RareCrate", "Rare Crate"),
	[32] = unlock("Bloom Boom weapon"),
	[33] = item("UniversalCrate", "Universal Crate"),
	[34] = unlock("Slime Splash effect"),
	[35] = item("UniversalCrate", "Universal Crate"),
	[36] = unlock("Knock Knock weapon"),
	[37] = item("UniversalCrate", "Universal Crate"),
	[38] = item("RareCrate", "Rare Crate"),
	[39] = item("UniversalCrate", "Universal Crate"),
	[40] = unlock("Porcu-Pop weapon"),
	[41] = item("UniversalCrate", "Universal Crate"),
	[42] = item("UniversalCrate", "Universal Crate"),
	[43] = item("UniversalCrate", "Universal Crate"),
	[44] = unlock("Zippy Zipper weapon"),
	[45] = item("UniversalCrate", "Universal Crate"),
	[46] = item("RareCrate", "Rare Crate"),
	[47] = item("UniversalCrate", "Universal Crate"),
	[48] = unlock("Pencil Pop weapon"),
	[49] = item("UniversalCrate", "Universal Crate"),
	[50] = item("EpicCrate", "Epic Crate"),
	[51] = item("UniversalCrate", "Universal Crate"),
	[52] = unlock("Goo Boo weapon"),
	[53] = item("UniversalCrate", "Universal Crate"),
	[54] = item("UniversalCrate", "Universal Crate"),
	[55] = item("EpicCrate", "Epic Crate"),
	[56] = unlock("Dirt Shark weapon"),
	[57] = item("UniversalCrate", "Universal Crate"),
	[58] = item("UniversalCrate", "Universal Crate"),
	[59] = item("UniversalCrate", "Universal Crate"),
	[60] = unlock("Bubblegum Boom weapon"),
	[61] = item("UniversalCrate", "Universal Crate"),
	[62] = item("RareCrate", "Rare Crate"),
	[63] = item("UniversalCrate", "Universal Crate"),
	[64] = unlock("Duck Drop weapon"),
	[65] = unlock("+10 maximum fuel"),
	[66] = item("UniversalCrate", "Universal Crate"),
	[67] = item("UniversalCrate", "Universal Crate"),
	[68] = unlock("Spring Chicken weapon"),
	[69] = item("UniversalCrate", "Universal Crate"),
	[70] = item("UniversalCrate", "Universal Crate"),
	[71] = item("UniversalCrate", "Universal Crate"),
	[72] = unlock("Cookie Crumble weapon"),
	[73] = item("UniversalCrate", "Universal Crate"),
	[74] = item("RareCrate", "Rare Crate"),
	[75] = item("EpicCrate", "Epic Crate"),
	[76] = unlock("Unicorn Dart weapon"),
	[77] = item("RareCrate", "Rare Crate"),
	[78] = unlock("Kitty Litter weapon"),
	[79] = item("UniversalCrate", "Universal Crate"),
	[80] = unlock("Puppy Patrol weapon"),
	[81] = item("UniversalCrate", "Universal Crate"),
	[82] = item("UniversalCrate", "Universal Crate"),
	[83] = unlock("Wheelie Trio weapon"),
	[84] = item("UniversalCrate", "Universal Crate"),
	[85] = item("UniversalCrate", "Universal Crate"),
	[86] = unlock("Stomp Stack weapon"),
	[87] = item("UniversalCrate", "Universal Crate"),
	[88] = item("UniversalCrate", "Universal Crate"),
	[89] = unlock("Crayon Rain weapon"),
	[90] = item("UniversalCrate", "Universal Crate"),
	[91] = item("RareCrate", "Rare Crate"),
	[92] = unlock("Zap Bug weapon"),
	[93] = item("UniversalCrate", "Universal Crate"),
	[94] = item("UniversalCrate", "Universal Crate"),
	[95] = unlock("Piggy Plunge weapon"),
	[96] = item("UniversalCrate", "Universal Crate"),
	[97] = item("EpicCrate", "Epic Crate"),
	[98] = unlock("Space Snacks weapon"),
	[99] = item("LegendaryCrate", "Legendary Crate"),
	[100] = unlock("Spooky Surprise weapon, +10 maximum fuel"),
} :: { [number]: LevelReward }

return RewardsConfig
