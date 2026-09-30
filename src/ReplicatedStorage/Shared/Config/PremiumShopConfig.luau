--!strict
-- Gamepasses and Robux products. Id 0 = not created yet: skipped, and FakePurchases grants
-- it in Studio. DataManager syncs pass ownership into profile.GamePasses under each DataKey,
-- so never rename a DataKey once a pass is selling.
-- Keys follow the candidate tables in docs/MONETIZATION.md.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DevProducts = require(ReplicatedStorage.Shared.Config.DevProducts)
local P = DevProducts.Pending

local PremiumShopConfig = {}

-- Display is the store card copy. Keep Blurb to about three words: a card is ~152px wide.
-- Robux prices come from MarketplaceService at runtime.
PremiumShopConfig.GamePasses = {
	VIP = { Id = 0, DataKey = "VIP", CurrencyMultiplier = 2,
		Display = { Name = "V.I.P", Blurb = "2x scrap + VIP tag" } },
}

PremiumShopConfig.Products = {
	CurrencySmall = { Id = P.CurrencySmall, Grant = { Currency = 1500 } },
	CurrencyMedium = { Id = P.CurrencyMedium, Grant = { Currency = 4500 } },
	CurrencyLarge = { Id = P.CurrencyLarge, Grant = { Currency = 12000 } },
	CurrencyHuge = { Id = P.CurrencyHuge, Grant = { Currency = 30000 } },
	-- Robux is the price shown while the product has no Id; OldRobux is the struck-through
	-- "was" price. Neither is ever charged.
	StarterPack = { Id = P.StarterPack, Robux = 129, OldRobux = 299, Grant = { Currency = 3000 } },
}

-- Dev-product-backed boost tiers, by BoostConfig tier key. BoostService resolves the grant.
PremiumShopConfig.ItemProducts = {
	CurrencyBoost2x = P.CurrencyBoost2x,
	CurrencyBoost4x = P.CurrencyBoost4x,
	CurrencyBoost6x = P.CurrencyBoost6x,
	CurrencyBoost8x = P.CurrencyBoost8x,
	XPBoost2x = P.XPBoost2x,
	XPBoost4x = P.XPBoost4x,
	XPBoost6x = P.XPBoost6x,
	XPBoost8x = P.XPBoost8x,
} :: { [string]: number }

-- Keys must match ItemProducts.
PremiumShopConfig.ItemDisplay = {
	CurrencyBoost2x = { Name = "2x Scrap", Blurb = "Permanent scrap boost" },
	CurrencyBoost4x = { Name = "4x Scrap", Blurb = "Permanent scrap boost" },
	CurrencyBoost6x = { Name = "6x Scrap", Blurb = "Permanent scrap boost" },
	CurrencyBoost8x = { Name = "8x Scrap", Blurb = "Permanent scrap boost" },
	XPBoost2x = { Name = "2x XP", Blurb = "Permanent class XP boost" },
	XPBoost4x = { Name = "4x XP", Blurb = "Permanent class XP boost" },
	XPBoost6x = { Name = "6x XP", Blurb = "Permanent class XP boost" },
	XPBoost8x = { Name = "8x XP", Blurb = "Permanent class XP boost" },
} :: { [string]: { Name: string, Blurb: string } }

-- DuplicateMedals is paid instead when a receipt arrives for a skin the player already owns.
export type SkinTier = { Name: string, Robux: number, DuplicateMedals: number }
export type SkinProduct = { Product: string, Tier: string, Name: string, Order: number }
export type MedalBundle = { Product: string, Name: string, Robux: number, Medals: number, Order: number }

-- Robux is the target price shown until the product has an id; the dashboard price is charged.
PremiumShopConfig.SkinTiers = {
	Low = { Name = "Low Tier", Robux = 289, DuplicateMedals = 250 },
	Mid = { Name = "Mid Tier", Robux = 975, DuplicateMedals = 900 },
	High = { Name = "High Tier", Robux = 1499, DuplicateMedals = 1400 },
} :: { [string]: SkinTier }

-- Paid skins sold directly, by SkinConfig id. The tier of each skin is an assumption until confirmed.
PremiumShopConfig.SkinProducts = {
	Pirate = { Product = "SkinPirate", Tier = "Low", Name = "Pirate", Order = 1 },
	Balloon = { Product = "SkinBalloon", Tier = "Low", Name = "Balloon", Order = 2 },
	Pixel = { Product = "SkinPixel", Tier = "Mid", Name = "Pixel", Order = 3 },
	Arcade = { Product = "SkinArcade", Tier = "Mid", Name = "Arcade", Order = 4 },
	Dragon = { Product = "SkinDragon", Tier = "High", Name = "Dragon", Order = 5 },
} :: { [string]: SkinProduct }

-- Medals are placeholders ("xx" in the spec). Medals per Robux must climb with the bundle size.
PremiumShopConfig.MedalBundles = {
	MedalBundle = { Product = "MedalBundle", Name = "Medal Bundle", Robux = 59, Medals = 50, Order = 1 },
	MedalBundleMega = { Product = "MedalBundleMega", Name = "Mega Medal Bundle", Robux = 199, Medals = 180, Order = 2 },
	MedalBundleSuper = { Product = "MedalBundleSuper", Name = "Super Medal Bundle", Robux = 385, Medals = 360, Order = 3 },
	MedalBundleUltra = { Product = "MedalBundleUltra", Name = "Ultra Medal Bundle", Robux = 1649, Medals = 1600, Order = 4 },
	MedalBundleExotic = { Product = "MedalBundleExotic", Name = "Exotic Medal Bundle", Robux = 3749, Medals = 3800, Order = 5 },
} :: { [string]: MedalBundle }

return PremiumShopConfig
