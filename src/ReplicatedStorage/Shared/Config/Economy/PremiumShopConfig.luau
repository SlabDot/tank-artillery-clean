--!strict
-- Gamepasses and Robux products. Id 0 = not created yet: skipped, and FakePurchases grants
-- it in Studio. DataManager syncs pass ownership into profile.GamePasses under each DataKey,
-- so never rename a DataKey once a pass is selling.
-- Keys follow the candidate tables in docs/MONETIZATION.md.

local DevProducts = require("@game/ReplicatedStorage/Shared/Config/Economy/DevProducts")
local P = DevProducts.Pending

local PremiumShopConfig = {}

-- Display is the store card copy. Keep Blurb to about three words: a card is ~152px wide.
-- Robux prices come from MarketplaceService at runtime.
PremiumShopConfig.GamePasses = {
	-- Skin is granted on purchase and again on each join while the pass is owned, so it can't be lost.
	-- Robux is only the price shown on the card; keep it equal to the pass's dashboard price.
	VIP = { Id = 2027031022, DataKey = "VIP", CurrencyMultiplier = 2, Skin = "Pirate", Robux = 499,
		Display = { Name = "V.I.P", Blurb = "2x medals + VIP tag" } },
}

export type Product = { Id: number, Robux: number, OldRobux: number?, Grant: { [string]: any } }

PremiumShopConfig.Products = {
	-- Robux is the price shown while the product has no Id; it is never charged. OldRobux, a struck-through "was"
	-- price, may only be set when the product was really sold at that price (no invented discounts). Items are
	-- inventory items, opened by AutoOpenController.
	-- Weapon unlocks a WeaponConfig weapon early; a player who already has it gets WeaponDuplicateMedals instead.
	StarterPack = {
		Id = P.StarterPack,
		Robux = 49,
		Grant = { Medals = 300, Items = { SkinTicket = 1 }, Weapon = "BubbleTrouble", WeaponDuplicateMedals = 150 },
	},
} :: { [string]: Product }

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
	CurrencyBoost2x = { Name = "2x Medals", Blurb = "Permanent medal boost" },
	CurrencyBoost4x = { Name = "4x Medals", Blurb = "Permanent medal boost" },
	CurrencyBoost6x = { Name = "6x Medals", Blurb = "Permanent medal boost" },
	CurrencyBoost8x = { Name = "8x Medals", Blurb = "Permanent medal boost" },
	XPBoost2x = { Name = "2x XP", Blurb = "Permanent class XP boost" },
	XPBoost4x = { Name = "4x XP", Blurb = "Permanent class XP boost" },
	XPBoost6x = { Name = "6x XP", Blurb = "Permanent class XP boost" },
	XPBoost8x = { Name = "8x XP", Blurb = "Permanent class XP boost" },
} :: { [string]: { Name: string, Blurb: string } }

-- DuplicateMedals is paid instead when a receipt arrives for a skin the player already owns.
export type SkinTier = { Name: string, Robux: number, DuplicateMedals: number }
export type SkinProduct = { Product: string, Tier: string, Name: string, Order: number }
export type WeaponProduct = { Product: string, Robux: number }
export type MedalBundle = { Product: string, Name: string, Robux: number, Medals: number, Order: number }

-- Robux is the target price shown until the product has an id; the dashboard price is charged.
PremiumShopConfig.SkinTiers = {
	Low = { Name = "Low Tier", Robux = 1159, DuplicateMedals = 600 },
	Mid = { Name = "Mid Tier", Robux = 3899, DuplicateMedals = 2000 },
	High = { Name = "High Tier", Robux = 5999, DuplicateMedals = 3500 },
} :: { [string]: SkinTier }

-- Paid skins sold directly (only to accounts that can't open crates), by SkinConfig id. The tier of each skin is an
-- assumption until confirmed.
PremiumShopConfig.SkinProducts = {
	Pirate = { Product = "SkinPirate", Tier = "Low", Name = "Pirate", Order = 1 },
	Balloon = { Product = "SkinBalloon", Tier = "Low", Name = "Balloon", Order = 2 },
	Pixel = { Product = "SkinPixel", Tier = "Mid", Name = "Pixel", Order = 3 },
	Arcade = { Product = "SkinArcade", Tier = "Mid", Name = "Arcade", Order = 4 },
	Dragon = { Product = "SkinDragon", Tier = "High", Name = "Dragon", Order = 5 },
} :: { [string]: SkinProduct }

PremiumShopConfig.MedalBundles = {
	MedalBundle = { Product = "MedalBundle", Name = "Medal Bundle", Robux = 59, Medals = 125, Order = 1 },
	MedalBundleMega = { Product = "MedalBundleMega", Name = "Mega Medal Bundle", Robux = 199, Medals = 450, Order = 2 },
	MedalBundleSuper = { Product = "MedalBundleSuper", Name = "Super Medal Bundle", Robux = 385, Medals = 1000, Order = 3 },
	MedalBundleUltra = { Product = "MedalBundleUltra", Name = "Ultra Medal Bundle", Robux = 1649, Medals = 4500, Order = 4 },
	MedalBundleExotic = { Product = "MedalBundleExotic", Name = "Exotic Medal Bundle", Robux = 3749, Medals = 11000, Order = 5 },
} :: { [string]: MedalBundle }

-- War weapons sold directly, by WeaponConfig id, priced by rarity (Epic 3,999, Legendary 5,999, Mythic 7,999).
-- Robux is shown until the Marketplace price loads; a receipt for one already owned pays Robux as Medals.
PremiumShopConfig.WeaponProducts = {
	SteelStampede = { Product = "WeaponSteelStampede", Robux = 3999 },
	WarthogRun = { Product = "WeaponWarthogRun", Robux = 3999 },
	BunkerBuster = { Product = "WeaponBunkerBuster", Robux = 5999 },
	Doomsday = { Product = "WeaponDoomsday", Robux = 5999 },
	Skybreaker = { Product = "WeaponSkybreaker", Robux = 7999 },
} :: { [string]: WeaponProduct }

-- Paid explosions sold directly, by ExplosionConfig id, priced by how rare they are in the Premium Blast Crate.
-- Same shape and duplicate rule as WeaponProducts.
PremiumShopConfig.ExplosionProducts = {
	GalaxyGulp = { Product = "ExplosionGalaxyGulp", Robux = 799 },
	DragonHiccup = { Product = "ExplosionDragonHiccup", Robux = 1199 },
	JackpotJamboree = { Product = "ExplosionJackpotJamboree", Robux = 1999 },
	RoyalCatastrophe = { Product = "ExplosionRoyalCatastrophe", Robux = 3199 },
} :: { [string]: WeaponProduct }

return PremiumShopConfig
