--!strict
-- The Supply Drop (docs/ECONOMY.md): match Medals fill a bar toward a set of prizes rolled in advance; opening the
-- last one starts a recharge, during which play still fills the next set but nothing opens until it ends or is skipped.

export type Roll = { id: string, weight: number }

local SupplyDropConfig = {}

-- The id the client names in OpenCrate to open the next prize; it is not a CrateConfig item.
SupplyDropConfig.Id = "SupplyDrop"

-- Medals of bar per prize, in order: about 2, 3 and 5 matches at roughly 10 Medals a match.
SupplyDropConfig.Costs = { 20, 30, 50 } :: { number }
-- A new set's bar starts this share of the first prize full.
SupplyDropConfig.HeadStart = 0.1
-- How much of a boost's extra Medals counts toward the bar: 0.2 makes a 2x boost about 17% less play, not half.
SupplyDropConfig.BoostShare = 0.2
-- Only match payouts fill the bar.
SupplyDropConfig.Source = "Round"

SupplyDropConfig.RechargeSeconds = 3 * 60 * 60

-- Skipping the recharge: offered only while at least one prize of the locked set is filled.
SupplyDropConfig.SkipProduct = "SupplySkip"
SupplyDropConfig.SkipRobux = 9

-- One weighted list per prize slot (CrateConfig.Items ids); each slot is better than the last.
SupplyDropConfig.Prizes = {
	{
		{ id = "WheelSpin", weight = 30 },
		{ id = "UniversalCrate", weight = 25 },
		{ id = "PickCard", weight = 25 },
		{ id = "CoinGacha", weight = 20 },
	},
	{
		{ id = "UniversalCrate", weight = 40 },
		{ id = "RareCrate", weight = 30 },
		{ id = "WheelSpin", weight = 15 },
		{ id = "PickCard", weight = 15 },
	},
	{
		{ id = "RareCrate", weight = 50 },
		{ id = "EpicCrate", weight = 35 },
		{ id = "SkinTicket", weight = 10 },
		{ id = "LegendaryCrate", weight = 5 },
	},
} :: { { Roll } }

return SupplyDropConfig
