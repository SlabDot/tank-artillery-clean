--!strict
-- Developer product ids for this experience, in one table so adding a product is one edit.
-- 0 = not created yet: the button shows "Coming soon", and FakePurchases grants it in Studio.
-- Verify ids with MarketplaceService:GetDeveloperProductsAsync(). GetProductInfo resolves ids
-- from any experience, so it cannot prove an id belongs to this one.
-- Keys follow docs/MONETIZATION.md and docs/ECONOMY.md.

local DevProducts = {}

DevProducts.Pending = {
	StarterPack = 0,
	WeaponUpgrade2 = 0,
	WeaponUpgrade3 = 0,
	WeaponUpgrade4 = 0,
	StreakSave = 0,
	CurrencyBoost2x = 0,
	CurrencyBoost4x = 0,
	CurrencyBoost6x = 0,
	CurrencyBoost8x = 0,
	XPBoost2x = 0,
	XPBoost4x = 0,
	XPBoost6x = 0,
	XPBoost8x = 0,
	WarCrate1 = 0,
	WarCrate10 = 0,
	WarCrate100 = 0,
	ExplosionCrate1 = 0,
	ExplosionCrate10 = 0,
	ExplosionCrate100 = 0,
	SkinCrate1 = 0,
	SkinCrate10 = 0,
	SkinCrate100 = 0,
	SkinPirate = 0,
	SkinBalloon = 0,
	SkinPixel = 0,
	SkinArcade = 0,
	SkinDragon = 0,
	MedalBundle = 0,
	MedalBundleMega = 0,
	MedalBundleSuper = 0,
	MedalBundleUltra = 0,
	MedalBundleExotic = 0,
} :: { [string]: number }

-- Dashboard name by id, so a GetDeveloperProductsAsync dump can be diffed against source.
DevProducts.Names = {} :: { [number]: string }

function DevProducts.IsOurs(id: number?): boolean
	return id ~= nil and id > 0 and DevProducts.Names[id] ~= nil
end

return DevProducts
