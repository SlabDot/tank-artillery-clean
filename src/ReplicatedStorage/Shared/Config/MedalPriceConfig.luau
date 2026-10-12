--!strict
-- Medal prices for buying a crate drop outright. Only accounts that may not buy paid random items (PolicyService
-- ArePaidRandomItemsRestricted) get this path, in place of the crates they can't open; see docs/MONETIZATION.md.
-- Weapons price by WeaponConfig rarity, explosions and skins by their tier. Anything sold for Robux
-- (PremiumShopConfig) has no Medal price: premium items stay Robux-only.

local MedalPriceConfig = {}

MedalPriceConfig.Weapon = {
	Common = 300,
	Uncommon = 600,
	Rare = 1200,
	Epic = 2500,
	Legendary = 5000,
	Mythic = 9000,
} :: { [string]: number }

MedalPriceConfig.Explosion = {
	Common = 300,
	Rare = 1200,
	Epic = 2500,
	Legendary = 5000,
} :: { [string]: number }

MedalPriceConfig.Skin = {
	Common = 300,
	Rare = 1200,
	Epic = 2500,
	Legendary = 5000,
} :: { [string]: number }

return MedalPriceConfig
