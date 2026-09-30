--!strict
-- Free rewards: the daily streak, per-session playtime gifts, the coin rolls behind Pick Any Card
-- and Coins Ball Gacha, and the timed coin boost. Rules and open questions: docs/ECONOMY.md.

export type GrantKind = "Coins" | "Medals" | "Keys" | "Item" | "CoinBoost"

export type Grant = {
	kind: GrantKind,
	-- Item id (CrateConfig.Items) for kind "Item".
	id: string?,
	-- Count, coins, medals or keys; seconds for kind "CoinBoost".
	amount: number,
}

export type Day = { text: string, blurb: string?, grants: { Grant } }

export type Gift = { minutes: number, text: string, grants: { Grant } }

export type CoinRoll = { amount: number, weight: number }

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
	{ minutes = 1, text = "100 Coins", grants = { { kind = "Coins", amount = 100 } } },
	{ minutes = 2, text = "100 Coins", grants = { { kind = "Coins", amount = 100 } } },
	{ minutes = 5, text = "2x Coins 10 min", grants = { { kind = "CoinBoost", amount = 600 } } },
	{ minutes = 10, text = "100 Coins", grants = { { kind = "Coins", amount = 100 } } },
	{ minutes = 15, text = "Pick Any Card", grants = { { kind = "Item", id = "PickCard", amount = 1 } } },
	{ minutes = 25, text = "300 Coins", grants = { { kind = "Coins", amount = 300 } } },
	{ minutes = 40, text = "2x Coins 10 min", grants = { { kind = "CoinBoost", amount = 600 } } },
	{ minutes = 60, text = "300 Coins", grants = { { kind = "Coins", amount = 300 } } },
	{ minutes = 90, text = "Pick Any Card", grants = { { kind = "Item", id = "PickCard", amount = 1 } } },
	{ minutes = 120, text = "Coins Ball Gacha", grants = { { kind = "Item", id = "CoinGacha", amount = 1 } } },
	{ minutes = 150, text = "300 Coins", grants = { { kind = "Coins", amount = 300 } } },
	{ minutes = 180, text = "Coins Ball Gacha", grants = { { kind = "Item", id = "CoinGacha", amount = 1 } } },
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
		{ amount = 50, weight = 40 },
		{ amount = 100, weight = 30 },
		{ amount = 200, weight = 18 },
		{ amount = 400, weight = 9 },
		{ amount = 1000, weight = 3 },
	} :: { CoinRoll },
}

RewardsConfig.CoinGacha = {
	{ amount = 100, weight = 45 },
	{ amount = 250, weight = 30 },
	{ amount = 500, weight = 17 },
	{ amount = 1000, weight = 6 },
	{ amount = 2500, weight = 2 },
} :: { CoinRoll }

-- Granted once when the account reaches the level. Empty until the designer fills Level Rewards.
RewardsConfig.LevelRewards = {} :: { [number]: { Grant } }

return RewardsConfig
