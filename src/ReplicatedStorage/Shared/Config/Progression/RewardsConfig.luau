--!strict
-- Free rewards: the daily streak, per-session playtime gifts, the medal rolls behind Pick Any Card
-- and Medal Ball Gacha, and the timed medal boost. Rules and open questions: docs/ECONOMY.md.

export type GrantKind = "Medals" | "Keys" | "Item" | "CoinBoost"

export type Grant = {
	kind: GrantKind,
	-- Item id (CrateConfig.Items) for kind "Item".
	id: string?,
	-- Count, medals or keys; seconds for kind "CoinBoost" (a timed medal payout boost).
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
		{ text = "Weapon Crate", blurb = "Free weapon!", grants = { { kind = "Item", id = "WeaponCrate", amount = 1 } } },
		{ text = "Wheel Spin", grants = { { kind = "Item", id = "WheelSpin", amount = 1 } } },
		{ text = "Purple Pack", blurb = "Super cool!", grants = { { kind = "Item", id = "PurplePack", amount = 1 } } },
		{ text = "100 Medals", grants = { { kind = "Medals", amount = 100 } } },
		{ text = "Skin Ticket", blurb = "Free skins!", grants = { { kind = "Item", id = "SkinTicket", amount = 1 } } },
	} :: { Day },
}

-- Minutes of play since joining this server. The list restarts every session.
RewardsConfig.Playtime = {
	{ minutes = 1, text = "5 Medals", grants = { { kind = "Medals", amount = 5 } } },
	{ minutes = 2, text = "5 Medals", grants = { { kind = "Medals", amount = 5 } } },
	{ minutes = 5, text = "2x Medals 10 min", grants = { { kind = "CoinBoost", amount = 600 } } },
	{ minutes = 10, text = "5 Medals", grants = { { kind = "Medals", amount = 5 } } },
	{ minutes = 15, text = "Pick Any Card", grants = { { kind = "Item", id = "PickCard", amount = 1 } } },
	{ minutes = 25, text = "15 Medals", grants = { { kind = "Medals", amount = 15 } } },
	{ minutes = 40, text = "2x Medals 10 min", grants = { { kind = "CoinBoost", amount = 600 } } },
	{ minutes = 60, text = "15 Medals", grants = { { kind = "Medals", amount = 15 } } },
	{ minutes = 90, text = "Pick Any Card", grants = { { kind = "Item", id = "PickCard", amount = 1 } } },
	{ minutes = 120, text = "Medal Ball Gacha", grants = { { kind = "Item", id = "CoinGacha", amount = 1 } } },
	{ minutes = 150, text = "15 Medals", grants = { { kind = "Medals", amount = 15 } } },
	{ minutes = 180, text = "Medal Ball Gacha", grants = { { kind = "Item", id = "CoinGacha", amount = 1 } } },
} :: { Gift }

RewardsConfig.CoinBoost = {
	Multiplier = 2,
	-- A new boost extends the running one; the total left never exceeds this.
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
	[3] = medals(8),
	[4] = unlock("Bubble Burst effect"),
	[5] = item("WeaponCrate", "Weapon Crate"),
	[6] = medals(15),
	[7] = medals(8),
	[8] = item("WeaponCrate", "Weapon Crate"),
	[9] = medals(8),
	[10] = unlock("Brick Tank skin"),
	[11] = medals(8),
	[12] = unlock("Dragon Sneeze weapon"),
	[13] = item("WeaponCrate", "Weapon Crate"),
	[14] = unlock("Frosty Fizzle effect"),
	[15] = medals(8),
	[16] = unlock("Bubble Trouble weapon"),
	[17] = item("WeaponCrate", "Weapon Crate"),
	[18] = medals(8),
	[19] = medals(8),
	[20] = unlock("Yo-Yo weapon"),
	[21] = medals(8),
	[22] = medals(15),
	[23] = medals(8),
	[24] = unlock("Popcorn Party weapon"),
	[25] = medals(75),
	[26] = medals(8),
	[27] = item("ExplosionCrate", "Effect Crate"),
	[28] = unlock("Sprout Scout weapon"),
	[29] = medals(8),
	[30] = unlock("+10 maximum fuel"),
	[31] = item("WeaponCrate", "Weapon Crate"),
	[32] = unlock("Bloom Boom weapon"),
	[33] = medals(8),
	[34] = unlock("Slime Splash effect"),
	[35] = medals(8),
	[36] = unlock("Knock Knock weapon"),
	[37] = medals(8),
	[38] = medals(40),
	[39] = medals(8),
	[40] = unlock("Porcu-Pop weapon"),
	[41] = item("WeaponCrate", "Weapon Crate"),
	[42] = medals(8),
	[43] = medals(8),
	[44] = unlock("Zippy Zipper weapon"),
	[45] = medals(8),
	[46] = item("WeaponCrate", "Weapon Crate"),
	[47] = medals(8),
	[48] = unlock("Pencil Pop weapon"),
	[49] = medals(8),
	[50] = medals(50),
	[51] = medals(15),
	[52] = unlock("Goo Boo weapon"),
	[53] = medals(15),
	[54] = medals(15),
	[55] = medals(75),
	[56] = unlock("Dirt Shark weapon"),
	[57] = medals(15),
	[58] = item("WeaponCrate", "Weapon Crate"),
	[59] = medals(15),
	[60] = unlock("Bubblegum Boom weapon"),
	[61] = medals(15),
	[62] = item("WeaponCrate", "Weapon Crate"),
	[63] = medals(15),
	[64] = unlock("Duck Drop weapon"),
	[65] = unlock("+10 maximum fuel"),
	[66] = medals(15),
	[67] = item("WeaponCrate", "Weapon Crate"),
	[68] = unlock("Spring Chicken weapon"),
	[69] = medals(15),
	[70] = medals(15),
	[71] = medals(15),
	[72] = unlock("Cookie Crumble weapon"),
	[73] = medals(15),
	[74] = item("WeaponCrate", "Weapon Crate"),
	[75] = medals(75),
	[76] = unlock("Unicorn Dart weapon"),
	[77] = medals(30),
	[78] = medals(15),
	[79] = medals(15),
	[80] = unlock("Puppy Patrol weapon"),
	[81] = medals(15),
	[82] = item("WeaponCrate", "Weapon Crate"),
	[83] = unlock("Wheelie Trio weapon"),
	[84] = medals(15),
	[85] = medals(15),
	[86] = unlock("Stomp Stack weapon"),
	[87] = medals(15),
	[88] = medals(15),
	[89] = unlock("Crayon Rain weapon"),
	[90] = medals(15),
	[91] = item("WeaponCrate", "Weapon Crate"),
	[92] = unlock("Zap Bug weapon"),
	[93] = medals(15),
	[94] = medals(15),
	[95] = unlock("Piggy Plunge weapon"),
	[96] = item("WeaponCrate", "Weapon Crate"),
	[97] = item("WeaponCrate", "Weapon Crate"),
	[98] = unlock("Space Snacks weapon"),
	[99] = medals(75),
	[100] = unlock("Spooky Surprise weapon, +10 maximum fuel"),
} :: { [number]: LevelReward }

return RewardsConfig
