--!strict
-- Crates bought with Robux, and the reward items that sit in a profile's Items until opened.
-- Weights need not sum to 100: every roll and every odds label uses weight / total, so the
-- shown odds are always the odds the server rolls. See docs/ECONOMY.md for the rules.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local P = require(ReplicatedStorage.Shared.Config.DevProducts).Pending

export type DropKind = "Skin" | "Explosion" | "Coins" | "Medals" | "Keys" | "Unknown"

export type Drop = {
	kind: DropKind,
	id: string,
	name: string,
	weight: number,
	amount: number?,
	-- Medals paid instead when the player already owns this Skin or Explosion.
	duplicateMedals: number?,
}

export type Pack = { count: number, product: string, robux: number }

export type Crate = {
	id: string,
	name: string,
	order: number,
	enabled: boolean,
	packs: { Pack },
	drops: { Drop },
}

export type Opener = "Drops" | "SkinTicket" | "PickCard" | "CoinGacha"

export type Item = {
	name: string,
	blurb: string?,
	order: number,
	-- nil = contents not defined yet: the item is kept and shows "Coming soon".
	opener: Opener?,
	keyCost: number?,
	drops: { Drop }?,
}

local CrateConfig = {}

CrateConfig.Crates = {
	War = {
		id = "War",
		name = "War Crate",
		order = 3,
		-- Contents are undefined in the spec (Zebra is listed twice), so this never sells.
		enabled = false,
		packs = {
			{ count = 1, product = "WarCrate1", robux = 499 },
			{ count = 10, product = "WarCrate10", robux = 4499 },
			{ count = 100, product = "WarCrate100", robux = 39999 },
		},
		drops = {
			{ kind = "Unknown", id = "Zebra", name = "Zebra", weight = 58 },
			{ kind = "Unknown", id = "ZebraB", name = "Zebra", weight = 25 },
			{ kind = "Unknown", id = "Elephant", name = "Elephant", weight = 10 },
			{ kind = "Unknown", id = "Rhino", name = "Rhino", weight = 5 },
			{ kind = "Unknown", id = "Secret", name = "Secret", weight = 2 },
		},
	},
	Explosion = {
		id = "Explosion",
		name = "Explosion Crate",
		order = 2,
		enabled = true,
		packs = {
			{ count = 1, product = "ExplosionCrate1", robux = 99 },
			{ count = 10, product = "ExplosionCrate10", robux = 899 },
			{ count = 100, product = "ExplosionCrate100", robux = 7999 },
		},
		drops = {
			{ kind = "Explosion", id = "GalaxyGulp", name = "Galaxy Gulp", weight = 59.4, duplicateMedals = 5 },
			{ kind = "Explosion", id = "DragonHiccup", name = "Dragon Hiccup", weight = 25, duplicateMedals = 10 },
			{ kind = "Explosion", id = "JackpotJamboree", name = "Jackpot Jamboree", weight = 10, duplicateMedals = 25 },
			{ kind = "Explosion", id = "RoyalCatastrophe", name = "Royal Catastrophe", weight = 5, duplicateMedals = 50 },
		},
	},
	Skin = {
		id = "Skin",
		name = "Skin Crate",
		order = 1,
		enabled = true,
		packs = {
			{ count = 1, product = "SkinCrate1", robux = 99 },
			{ count = 10, product = "SkinCrate10", robux = 899 },
			{ count = 100, product = "SkinCrate100", robux = 7999 },
		},
		drops = {
			{ kind = "Skin", id = "Pirate", name = "Pirate", weight = 59.4, duplicateMedals = 5 },
			{ kind = "Skin", id = "Balloon", name = "Balloon", weight = 25, duplicateMedals = 10 },
			{ kind = "Skin", id = "Pixel", name = "Pixel", weight = 10, duplicateMedals = 25 },
			{ kind = "Skin", id = "Arcade", name = "Arcade", weight = 5, duplicateMedals = 50 },
			{ kind = "Skin", id = "Dragon", name = "Dragon", weight = 0.5, duplicateMedals = 150 },
		},
	},
} :: { [string]: Crate }

-- Unopened reward items, keyed by the id stored in profile Items.
CrateConfig.Items = {
	SkinTicket = { name = "Skin Ticket", blurb = "Free skins!", order = 1, opener = "SkinTicket" },
	PickCard = { name = "Pick Any Card", blurb = "Pick 1 of 3 cards", order = 2, opener = "PickCard" },
	CoinGacha = { name = "Coins Ball Gacha", blurb = "Random coin ball", order = 3, opener = "CoinGacha" },
	CardboardCrate = { name = "Cardboard Crate", order = 4 },
	WeaponCrate = { name = "Weapon Crate", blurb = "Free weapon!", order = 5 },
	WheelSpin = { name = "Wheel Spin", order = 6 },
	PurplePack = { name = "Purple Pack", blurb = "Super cool!", order = 7 },
} :: { [string]: Item }

-- A skin ticket rolls the Skin Crate odds over the paid skins the player does not own yet.
CrateConfig.SkinTicketCrate = "Skin"
-- Paid when a skin ticket is opened by a player who owns every paid skin.
CrateConfig.SkinTicketFallbackMedals = 50
-- Most items one OpenCrate request may open.
CrateConfig.MaxOpenPerRequest = 10

function CrateConfig.TotalWeight(drops: { Drop }): number
	local total = 0
	for _, drop in drops do
		total += math.max(0, drop.weight)
	end
	return total
end

-- Percentage chance of each drop, in list order.
function CrateConfig.Odds(drops: { Drop }): { number }
	local total = CrateConfig.TotalWeight(drops)
	local odds = {}
	for index, drop in drops do
		odds[index] = if total > 0 then math.max(0, drop.weight) / total * 100 else 0
	end
	return odds
end

function CrateConfig.FindPack(productKey: string): (Crate?, Pack?)
	for _, crate in CrateConfig.Crates do
		for _, pack in crate.packs do
			if pack.product == productKey then
				return crate, pack
			end
		end
	end
	return nil, nil
end

function CrateConfig.ProductId(productKey: string): number
	return P[productKey] or 0
end

return CrateConfig
