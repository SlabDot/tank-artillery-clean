--!strict
-- Crates bought with Robux or Medals, and the reward items that sit in a profile's Items until opened.
-- Weights need not sum to 100: every roll and every odds label uses weight / total, so the
-- shown odds are always the odds the server rolls. See docs/ECONOMY.md for the rules.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local P = require(ReplicatedStorage.Shared.Config.DevProducts).Pending

-- "WeaponXp" goes to one random weapon the player has; "Weapon" is a War Crate weapon (WeaponConfig `paid`).
export type DropKind = "Skin" | "Explosion" | "Weapon" | "WeaponXp" | "Medals" | "Keys" | "Unknown"

export type Drop = {
	kind: DropKind,
	id: string,
	name: string,
	weight: number,
	amount: number?,
	-- Medals paid instead when the player already owns this Skin, Explosion or Weapon.
	duplicateMedals: number?,
}

-- A Robux pack names a DevProducts product; a Medal pack costs `medals` and is opened in game.
export type Pack = { count: number, product: string?, robux: number?, medals: number? }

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

-- The spec's War Crate odds (58 / 25 / 10 / 5 / 2) in order of weapon strength, weakest most common.
local WAR_DROPS: { Drop } = {
	{ kind = "Weapon", id = "SteelStampede", name = "Steel Stampede", weight = 58, duplicateMedals = 25 },
	{ kind = "Weapon", id = "WarthogRun", name = "Warthog Run", weight = 25, duplicateMedals = 50 },
	{ kind = "Weapon", id = "BunkerBuster", name = "Bunker Buster", weight = 10, duplicateMedals = 100 },
	{ kind = "Weapon", id = "Doomsday", name = "Doomsday", weight = 5, duplicateMedals = 200 },
	{ kind = "Weapon", id = "Skybreaker", name = "Skybreaker", weight = 2, duplicateMedals = 400 },
}

local EXPLOSION_DROPS: { Drop } = {
	{ kind = "Explosion", id = "GalaxyGulp", name = "Galaxy Gulp", weight = 59.4, duplicateMedals = 5 },
	{ kind = "Explosion", id = "DragonHiccup", name = "Dragon Hiccup", weight = 25, duplicateMedals = 10 },
	{ kind = "Explosion", id = "JackpotJamboree", name = "Jackpot Jamboree", weight = 10, duplicateMedals = 25 },
	{ kind = "Explosion", id = "RoyalCatastrophe", name = "Royal Catastrophe", weight = 5, duplicateMedals = 50 },
}

local SKIN_DROPS: { Drop } = {
	{ kind = "Skin", id = "Pirate", name = "Pirate", weight = 59.4, duplicateMedals = 5 },
	{ kind = "Skin", id = "Balloon", name = "Balloon", weight = 25, duplicateMedals = 10 },
	{ kind = "Skin", id = "Pixel", name = "Pixel", weight = 10, duplicateMedals = 25 },
	{ kind = "Skin", id = "Arcade", name = "Arcade", weight = 5, duplicateMedals = 50 },
	{ kind = "Skin", id = "Dragon", name = "Dragon", weight = 0.5, duplicateMedals = 150 },
}

-- Weapon XP lands on a random weapon the player already has, so the crate never skips an unlock level.
local WEAPON_XP_DROPS: { Drop } = {
	{ kind = "WeaponXp", id = "Xp250", name = "250 Weapon XP", weight = 50, amount = 250 },
	{ kind = "WeaponXp", id = "Xp500", name = "500 Weapon XP", weight = 30, amount = 500 },
	{ kind = "WeaponXp", id = "Xp1000", name = "1,000 Weapon XP", weight = 15, amount = 1000 },
	{ kind = "WeaponXp", id = "Xp2500", name = "2,500 Weapon XP", weight = 5, amount = 2500 },
}

-- Free reward items pay at the same scale as Pick Any Card and the Medal Ball (a few Medals), not crate prices.
local CARDBOARD_DROPS: { Drop } = {
	{ kind = "Medals", id = "Medals1", name = "1 Medal", weight = 35, amount = 1 },
	{ kind = "Medals", id = "Medals2", name = "2 Medals", weight = 25, amount = 2 },
	{ kind = "Medals", id = "Medals3", name = "3 Medals", weight = 12, amount = 3 },
	{ kind = "Keys", id = "Keys1", name = "1 Key", weight = 15, amount = 1 },
	{ kind = "WeaponXp", id = "Xp250", name = "250 Weapon XP", weight = 13, amount = 250 },
}

local PURPLE_DROPS: { Drop } = {
	{ kind = "Medals", id = "Medals3", name = "3 Medals", weight = 30, amount = 3 },
	{ kind = "Medals", id = "Medals5", name = "5 Medals", weight = 22, amount = 5 },
	{ kind = "Medals", id = "Medals10", name = "10 Medals", weight = 8, amount = 10 },
	{ kind = "Keys", id = "Keys3", name = "3 Keys", weight = 17, amount = 3 },
	{ kind = "WeaponXp", id = "Xp500", name = "500 Weapon XP", weight = 18, amount = 500 },
	{ kind = "Explosion", id = "GalaxyGulp", name = "Galaxy Gulp", weight = 5, duplicateMedals = 5 },
}

-- In wheel order, clockwise from the top: the reveal wheel lands on the slice the server rolled.
local WHEEL_DROPS: { Drop } = {
	{ kind = "Medals", id = "Medals1", name = "1 Medal", weight = 22, amount = 1 },
	{ kind = "Keys", id = "Keys1", name = "1 Key", weight = 15, amount = 1 },
	{ kind = "Medals", id = "Medals2", name = "2 Medals", weight = 18, amount = 2 },
	{ kind = "WeaponXp", id = "Xp250", name = "250 Weapon XP", weight = 14, amount = 250 },
	{ kind = "Medals", id = "Medals3", name = "3 Medals", weight = 12, amount = 3 },
	{ kind = "Keys", id = "Keys3", name = "3 Keys", weight = 8, amount = 3 },
	{ kind = "Medals", id = "Medals5", name = "5 Medals", weight = 8, amount = 5 },
	{ kind = "Medals", id = "Medals25", name = "25 Medals", weight = 3, amount = 25 },
}

local MEDAL_PACKS: { Pack } = {
	{ count = 1, medals = 500 },
	{ count = 10, medals = 5000 },
}

CrateConfig.Crates = {
	War = {
		id = "War",
		name = "War Crate",
		order = 4,
		enabled = true,
		packs = {
			{ count = 1, product = "WarCrate1", robux = 499 },
			{ count = 10, product = "WarCrate10", robux = 4499 },
			{ count = 100, product = "WarCrate100", robux = 39999 },
		},
		drops = WAR_DROPS,
	},
	Weapon = {
		id = "Weapon",
		name = "Weapons Crate",
		order = 3,
		enabled = true,
		packs = MEDAL_PACKS,
		drops = WEAPON_XP_DROPS,
	},
	Explosion = {
		id = "Explosion",
		name = "Blast Crate",
		order = 2,
		enabled = true,
		packs = {
			{ count = 1, product = "ExplosionCrate1", robux = 99 },
			{ count = 10, product = "ExplosionCrate10", robux = 899 },
			{ count = 100, product = "ExplosionCrate100", robux = 7999 },
			MEDAL_PACKS[1],
			MEDAL_PACKS[2],
		},
		drops = EXPLOSION_DROPS,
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
			MEDAL_PACKS[1],
			MEDAL_PACKS[2],
		},
		drops = SKIN_DROPS,
	},
} :: { [string]: Crate }

-- Unopened reward items, keyed by the id stored in profile Items.
CrateConfig.Items = {
	SkinTicket = { name = "Skin Ticket", blurb = "Free skins!", order = 1, opener = "SkinTicket" },
	PickCard = { name = "Pick Any Card", blurb = "Pick 1 of 3 cards", order = 2, opener = "PickCard" },
	CoinGacha = { name = "Medal Ball Gacha", blurb = "Random medal ball", order = 3, opener = "CoinGacha" },
	CardboardCrate = { name = "Cardboard Crate", blurb = "A little surprise!", order = 4, opener = "Drops", drops = CARDBOARD_DROPS },
	WeaponCrate = { name = "Weapon Crate", blurb = "Free weapon XP!", order = 5, opener = "Drops", drops = WEAPON_XP_DROPS },
	WheelSpin = { name = "Wheel Spin", blurb = "Spin to win!", order = 6, opener = "Drops", drops = WHEEL_DROPS },
	PurplePack = { name = "Purple Pack", blurb = "Super cool!", order = 7, opener = "Drops", drops = PURPLE_DROPS },
	ExplosionCrate = { name = "Effect Crate", blurb = "Free effect!", order = 8, opener = "Drops", drops = EXPLOSION_DROPS },
} :: { [string]: Item }

-- Shown once to a new player as five crate rolls. Rigged on purpose: everyone gets the same level-0
-- weapons, which are already unlocked, so the reveal only presents them.
CrateConfig.Starter = {
	id = "Starter",
	name = "Starter Crates",
	weapons = { "PopShot", "TripleScoop", "TickTock", "KittyLitter", "DonutDash" },
	delaySeconds = 4,
}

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

-- The Medal pack of `count` crates, if this crate sells one.
function CrateConfig.MedalPack(crate: Crate, count: number): Pack?
	for _, pack in crate.packs do
		if pack.medals and pack.count == count then
			return pack
		end
	end
	return nil
end

function CrateConfig.FindPack(productKey: string): (Crate?, Pack?)
	for _, crate in CrateConfig.Crates do
		for _, pack in crate.packs do
			if pack.product ~= nil and pack.product == productKey then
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
