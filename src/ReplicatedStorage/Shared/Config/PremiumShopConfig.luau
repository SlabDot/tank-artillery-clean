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

return PremiumShopConfig
