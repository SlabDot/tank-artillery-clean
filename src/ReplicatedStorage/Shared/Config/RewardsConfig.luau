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
		{ text = "1 Key", grants = { { kind = "Keys", amount = 1 } } },
		{ text = "Cardboard Crate", grants = { { kind = "Item", id = "CardboardCrate", amount = 1 } } },
		{ text = "Weapon Crate", blurb = "Free weapon!", grants = { { kind = "Item", id = "WeaponCrate", amount = 1 } } },
		{ text = "Wheel Spin", grants = { { kind = "Item", id = "WheelSpin", amount = 1 } } },
		{ text = "Purple Pack", blurb = "Super cool!", grants = { { kind = "Item", id = "PurplePack", amount = 1 } } },
		{ text = "10 Keys", grants = { { kind = "Keys", amount = 10 } } },
		{ text = "Skin Ticket", blurb = "Free skins!", grants = { { kind = "Item", id = "SkinTicket", amount = 1 } } },
	} :: { Day },
}

-- Minutes of play since joining this server. The list restarts every session.
RewardsConfig.Playtime = {
	{ minutes = 1, text = "1 Medal", grants = { { kind = "Medals", amount = 1 } } },
	{ minutes = 3, text = "Weapon Crate", grants = { { kind = "Item", id = "WeaponCrate", amount = 1 } } },
	{ minutes = 5, text = "2x Medals 10 min", grants = { { kind = "CoinBoost", amount = 600 } } },
	{ minutes = 10, text = "3 Medals", grants = { { kind = "Medals", amount = 3 } } },
	{ minutes = 15, text = "Pick Any Card", grants = { { kind = "Item", id = "PickCard", amount = 1 } } },
	{ minutes = 25, text = "Effect Crate", grants = { { kind = "Item", id = "ExplosionCrate", amount = 1 } } },
	{ minutes = 40, text = "2x Medals 10 min", grants = { { kind = "CoinBoost", amount = 600 } } },
	{ minutes = 60, text = "5 Medals", grants = { { kind = "Medals", amount = 5 } } },
	{ minutes = 90, text = "Pick Any Card", grants = { { kind = "Item", id = "PickCard", amount = 1 } } },
	{ minutes = 120, text = "Medal Ball Gacha", grants = { { kind = "Item", id = "CoinGacha", amount = 1 } } },
	{ minutes = 150, text = "3 Medals", grants = { { kind = "Medals", amount = 3 } } },
	{ minutes = 180, text = "Skin Ticket", grants = { { kind = "Item", id = "SkinTicket", amount = 1 } } },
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
		{ amount = 1, weight = 40 },
		{ amount = 2, weight = 30 },
		{ amount = 3, weight = 18 },
		{ amount = 5, weight = 9 },
		{ amount = 10, weight = 3 },
	} :: { CoinRoll },
}

RewardsConfig.CoinGacha = {
	{ amount = 1, weight = 45 },
	{ amount = 3, weight = 30 },
	{ amount = 5, weight = 17 },
	{ amount = 10, weight = 6 },
	{ amount = 25, weight = 2 },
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
	[2] = unlock("Scrapyard Tank skin"),
	[3] = medals(5),
	[4] = unlock("Bubble Burst effect"),
	[5] = medals(5),
	[6] = unlock("Wooden Tank skin"),
	[7] = medals(5),
	[8] = item("WeaponCrate", "Weapon Crate"),
	[9] = medals(5),
	[10] = unlock("Brick Tank skin"),
	[11] = medals(5),
	[12] = unlock("Dragon Sneeze weapon"),
	[13] = medals(5),
	[14] = unlock("Frosty Fizzle effect"),
	[15] = medals(5),
	[16] = unlock("Bubble Trouble weapon"),
	[17] = item("SkinTicket", "Skin Ticket"),
	[18] = unlock("Pencil Tank skin"),
	[19] = medals(5),
	[20] = unlock("Yo-Yo weapon"),
	[21] = medals(5),
	[22] = unlock("Petal Pop effect"),
	[23] = medals(5),
	[24] = unlock("Popcorn Party weapon"),
	[25] = medals(50),
	[26] = unlock("Garden Tank skin"),
	[27] = item("ExplosionCrate", "Effect Crate"),
	[28] = unlock("Sprout Scout weapon"),
	[29] = medals(5),
	[30] = unlock("+10 maximum fuel"),
	[31] = medals(5),
	[32] = unlock("Bloom Boom weapon"),
	[33] = medals(5),
	[34] = unlock("Slime Splash effect"),
	[35] = medals(5),
	[36] = unlock("Knock Knock weapon"),
	[37] = item("WeaponCrate", "Weapon Crate"),
	[38] = unlock("Snow Tank skin"),
	[39] = medals(5),
	[40] = unlock("Porcu-Pop weapon"),
	[41] = medals(5),
	[42] = medals(5),
	[43] = medals(5),
	[44] = unlock("Zippy Zipper weapon"),
	[45] = medals(5),
	[46] = unlock("Party Poof effect"),
	[47] = item("SkinTicket", "Skin Ticket"),
	[48] = unlock("Pencil Pop weapon"),
	[49] = medals(5),
	[50] = unlock("Burger Tank skin"),
	[51] = medals(10),
	[52] = unlock("Goo Boo weapon"),
	[53] = medals(10),
	[54] = medals(10),
	[55] = medals(50),
	[56] = unlock("Dirt Shark weapon"),
	[57] = item("ExplosionCrate", "Effect Crate"),
	[58] = unlock("Galaxy Gulp effect"),
	[59] = medals(10),
	[60] = unlock("Bubblegum Boom weapon"),
	[61] = medals(10),
	[62] = medals(10),
	[63] = medals(10),
	[64] = unlock("Duck Drop weapon"),
	[65] = unlock("+10 maximum fuel"),
	[66] = medals(10),
	[67] = item("WeaponCrate", "Weapon Crate"),
	[68] = unlock("Spring Chicken weapon"),
	[69] = medals(10),
	[70] = unlock("Roadwork Tank skin"),
	[71] = medals(10),
	[72] = unlock("Cookie Crumble weapon"),
	[73] = medals(10),
	[74] = unlock("Dragon Hiccup effect"),
	[75] = medals(50),
	[76] = unlock("Unicorn Dart weapon"),
	[77] = item("SkinTicket", "Skin Ticket"),
	[78] = medals(10),
	[79] = medals(10),
	[80] = unlock("Puppy Patrol weapon"),
	[81] = medals(10),
	[82] = medals(10),
	[83] = unlock("Wheelie Trio weapon"),
	[84] = medals(10),
	[85] = unlock("Jackpot Jamboree effect"),
	[86] = unlock("Stomp Stack weapon"),
	[87] = item("ExplosionCrate", "Effect Crate"),
	[88] = medals(10),
	[89] = unlock("Crayon Rain weapon"),
	[90] = unlock("Bumper Tank skin"),
	[91] = medals(10),
	[92] = unlock("Zap Bug weapon"),
	[93] = medals(10),
	[94] = medals(10),
	[95] = unlock("Piggy Plunge weapon"),
	[96] = item("WeaponCrate", "Weapon Crate"),
	[97] = unlock("Royal Cat-astrophe effect"),
	[98] = unlock("Space Snacks weapon"),
	[99] = medals(50),
	[100] = unlock("Spooky Surprise weapon, +10 maximum fuel"),
} :: { [number]: LevelReward }

return RewardsConfig
