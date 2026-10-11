--!strict
-- Developer product ids for this experience, in one table so adding a product is one edit.
-- 0 = not created yet: the button shows "Coming soon", and FakePurchases grants it in Studio.
-- Verify ids with MarketplaceService:GetDeveloperProductsAsync(). GetProductInfo resolves ids
-- from any experience, so it cannot prove an id belongs to this one.
-- Keys follow docs/MONETIZATION.md and docs/ECONOMY.md.

local DevProducts = {}

DevProducts.Pending = {
	StarterPack = 3717822814,
	WeaponUpgrade2 = 3717822834,
	WeaponUpgrade3 = 3717822841,
	WeaponUpgrade4 = 3717822846,
	StreakSave = 3717822853,
	CurrencyBoost2x = 3717822857,
	CurrencyBoost4x = 3717822860,
	CurrencyBoost6x = 3717822861,
	CurrencyBoost8x = 3717822862,
	XPBoost2x = 3717822866,
	XPBoost4x = 3717822868,
	XPBoost6x = 3717822871,
	XPBoost8x = 3717822874,
	WarCrate1 = 3717822897,
	WarCrate10 = 3717822900,
	WarCrate100 = 3717822903,
	ExplosionCrate1 = 3717822887,
	ExplosionCrate10 = 3717822891,
	ExplosionCrate100 = 3717822894,
	SkinCrate1 = 3717822875,
	SkinCrate10 = 3717822880,
	SkinCrate100 = 3717822884,
	SkinPirate = 3717822907,
	SkinBalloon = 3717822912,
	SkinPixel = 3717822916,
	SkinArcade = 3717822921,
	SkinDragon = 3717822924,
	MedalBundle = 3717822925,
	MedalBundleMega = 3717822930,
	MedalBundleSuper = 3717822934,
	MedalBundleUltra = 3717822938,
	MedalBundleExotic = 3717822945,
	WeaponSteelStampede = 3717865085,
	WeaponWarthogRun = 3717865087,
	WeaponBunkerBuster = 3717865092,
	WeaponDoomsday = 3717865094,
	WeaponSkybreaker = 3717865096,
	ExplosionGalaxyGulp = 3717865822,
	ExplosionDragonHiccup = 3717865828,
	ExplosionJackpotJamboree = 3717865830,
	ExplosionRoyalCatastrophe = 3717865834,
} :: { [string]: number }

-- Dashboard name by id, so a GetDeveloperProductsAsync dump can be diffed against source.
DevProducts.Names = {
	[3717822814] = "StarterPack",
	[3717822834] = "WeaponUpgrade2",
	[3717822841] = "WeaponUpgrade3",
	[3717822846] = "WeaponUpgrade4",
	[3717822853] = "StreakSave",
	[3717822857] = "CurrencyBoost2x",
	[3717822860] = "CurrencyBoost4x",
	[3717822861] = "CurrencyBoost6x",
	[3717822862] = "CurrencyBoost8x",
	[3717822866] = "XPBoost2x",
	[3717822868] = "XPBoost4x",
	[3717822871] = "XPBoost6x",
	[3717822874] = "XPBoost8x",
	[3717822897] = "WarCrate1",
	[3717822900] = "WarCrate10",
	[3717822903] = "WarCrate100",
	[3717822887] = "ExplosionCrate1",
	[3717822891] = "ExplosionCrate10",
	[3717822894] = "ExplosionCrate100",
	[3717822875] = "SkinCrate1",
	[3717822880] = "SkinCrate10",
	[3717822884] = "SkinCrate100",
	[3717822907] = "SkinPirate",
	[3717822912] = "SkinBalloon",
	[3717822916] = "SkinPixel",
	[3717822921] = "SkinArcade",
	[3717822924] = "SkinDragon",
	[3717822925] = "MedalBundle",
	[3717822930] = "MedalBundleMega",
	[3717822934] = "MedalBundleSuper",
	[3717822938] = "MedalBundleUltra",
	[3717822945] = "MedalBundleExotic",
	[3717865085] = "WeaponSteelStampede",
	[3717865087] = "WeaponWarthogRun",
	[3717865092] = "WeaponBunkerBuster",
	[3717865094] = "WeaponDoomsday",
	[3717865096] = "WeaponSkybreaker",
	[3717865822] = "ExplosionGalaxyGulp",
	[3717865828] = "ExplosionDragonHiccup",
	[3717865830] = "ExplosionJackpotJamboree",
	[3717865834] = "ExplosionRoyalCatastrophe",
} :: { [number]: string }

function DevProducts.IsOurs(id: number?): boolean
	return id ~= nil and id > 0 and DevProducts.Names[id] ~= nil
end

return DevProducts
