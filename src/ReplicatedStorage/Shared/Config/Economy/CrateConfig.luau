--!strict
-- Crates bought with Robux or Medals, and the reward items that sit in a profile's Items until opened.
-- Weights need not sum to 100: every roll and every odds label uses weight / total, so the
-- shown odds are always the odds the server rolls. See docs/ECONOMY.md for the rules.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local P = require(ReplicatedStorage.Shared.Config.Economy.DevProducts).Pending

-- "WeaponXp" goes to one random weapon the player has; "Weapon" is any weapon, owned from then on whatever the level.
export type DropKind = "Skin" | "Explosion" | "Weapon" | "WeaponXp" | "Medals" | "Keys" | "Unknown"

export type Drop = {
	kind: DropKind,
	id: string,
	name: string,
	weight: number,
	amount: number?,
	-- Medals paid instead when the player already has this Skin, Explosion or Weapon (by level or by owning it).
	duplicateMedals: number?,
	-- Weapon XP for that weapon instead, when the player already has this Weapon.
	duplicateXp: number?,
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

-- The designer's odds (GameDocumentation/crates), most common first. Free crates sell for Medals, paid ones for Robux.
-- Rarest last, matching each weapon's rarity (Epic, Legendary, Mythic) and its direct Robux price.
local WAR_DROPS: { Drop } = {
	{ kind = "Weapon", id = "SteelStampede", name = "Steel Stampede", weight = 58, duplicateMedals = 250 },
	{ kind = "Weapon", id = "WarthogRun", name = "Warthog Run", weight = 25, duplicateMedals = 400 },
	{ kind = "Weapon", id = "BunkerBuster", name = "Bunker Buster", weight = 10, duplicateMedals = 750 },
	{ kind = "Weapon", id = "Doomsday", name = "Doomsday", weight = 5, duplicateMedals = 1500 },
	{ kind = "Weapon", id = "Skybreaker", name = "Skybreaker", weight = 2, duplicateMedals = 3000 },
}

-- A free weapon's chance per roll comes from its rarity; the 30 weapons sum to 100.
-- A weapon the player already has levels it up instead.
local FREE_WEAPON_ODDS: { [string]: { weight: number, duplicateXp: number } } = {
	Common = { weight = 15, duplicateXp = 250 },
	Uncommon = { weight = 6, duplicateXp = 500 },
	Rare = { weight = 2, duplicateXp = 1000 },
	Epic = { weight = 0.9, duplicateXp = 1500 },
	Legendary = { weight = 0.4, duplicateXp = 2500 },
	Mythic = { weight = 0.1, duplicateXp = 4000 },
}

local FREE_WEAPONS: { { id: string, name: string, rarity: string } } = {
	{ id = "PopShot", name = "Pop Shot", rarity = "Common" },
	{ id = "TripleScoop", name = "Triple Scoop", rarity = "Common" },
	{ id = "TickTock", name = "Tick-Tock", rarity = "Common" },
	{ id = "KittyLitter", name = "Kitty Litter", rarity = "Uncommon" },
	{ id = "DonutDash", name = "Donut Dash", rarity = "Uncommon" },
	{ id = "DragonSneeze", name = "Dragon Sneeze", rarity = "Uncommon" },
	{ id = "YoYo", name = "Yo-Yo", rarity = "Uncommon" },
	{ id = "PopcornParty", name = "Popcorn Party", rarity = "Uncommon" },
	{ id = "BubbleTrouble", name = "Bubble Trouble", rarity = "Rare" },
	{ id = "SproutScout", name = "Sprout Scout", rarity = "Rare" },
	{ id = "BloomBoom", name = "Bloom Boom", rarity = "Rare" },
	{ id = "KnockKnock", name = "Knock Knock", rarity = "Rare" },
	{ id = "PorcuPop", name = "Porcu-Pop", rarity = "Rare" },
	{ id = "ZippyZipper", name = "Zippy Zipper", rarity = "Rare" },
	{ id = "GooBoo", name = "Goo Boo", rarity = "Rare" },
	{ id = "BubblegumBoom", name = "Bubblegum Boom", rarity = "Rare" },
	{ id = "PencilPop", name = "Pencil Pop", rarity = "Epic" },
	{ id = "DirtShark", name = "Dirt Shark", rarity = "Epic" },
	{ id = "DuckDrop", name = "Duck Drop", rarity = "Epic" },
	{ id = "SpringChicken", name = "Spring Chicken", rarity = "Epic" },
	{ id = "CookieCrumble", name = "Cookie Crumble", rarity = "Epic" },
	{ id = "WheelieTrio", name = "Wheelie Trio", rarity = "Epic" },
	{ id = "StompStack", name = "Stomp Stack", rarity = "Epic" },
	{ id = "CrayonRain", name = "Crayon Rain", rarity = "Epic" },
	{ id = "UnicornDart", name = "Unicorn Dart", rarity = "Legendary" },
	{ id = "PuppyPatrol", name = "Puppy Patrol", rarity = "Legendary" },
	{ id = "ZapBug", name = "Zap Bug", rarity = "Legendary" },
	{ id = "PiggyPlunge", name = "Piggy Plunge", rarity = "Legendary" },
	{ id = "SpaceSnacks", name = "Space Snacks", rarity = "Mythic" },
	{ id = "SpookySurprise", name = "Spooky Surprise", rarity = "Mythic" },
}

local FREE_WEAPON_DROPS: { Drop } = {}
for _, weapon in FREE_WEAPONS do
	local odds = FREE_WEAPON_ODDS[weapon.rarity]
	table.insert(FREE_WEAPON_DROPS, {
		kind = "Weapon",
		id = weapon.id,
		name = weapon.name,
		weight = odds.weight,
		duplicateXp = odds.duplicateXp,
	})
end

local FREE_EXPLOSION_DROPS: { Drop } = {
	{ kind = "Explosion", id = "ClassicKaboom", name = "Classic Kaboom", weight = 45, duplicateMedals = 60 },
	{ kind = "Explosion", id = "BubbleBurst", name = "Bubble Burst", weight = 28, duplicateMedals = 60 },
	{ kind = "Explosion", id = "SlimeSplash", name = "Slime Splash", weight = 15, duplicateMedals = 80 },
	{ kind = "Explosion", id = "FrostyFizzle", name = "Frosty Fizzle", weight = 7, duplicateMedals = 120 },
	{ kind = "Explosion", id = "PetalPop", name = "Petal Pop", weight = 3, duplicateMedals = 200 },
	{ kind = "Explosion", id = "PartyPoof", name = "Party Poof", weight = 2, duplicateMedals = 400 },
}

local EXPLOSION_DROPS: { Drop } = {
	{ kind = "Explosion", id = "GalaxyGulp", name = "Galaxy Gulp", weight = 58, duplicateMedals = 150 },
	{ kind = "Explosion", id = "DragonHiccup", name = "Dragon Hiccup", weight = 30, duplicateMedals = 250 },
	{ kind = "Explosion", id = "JackpotJamboree", name = "Jackpot Jamboree", weight = 10, duplicateMedals = 500 },
	{ kind = "Explosion", id = "RoyalCatastrophe", name = "Royal Catastrophe", weight = 2, duplicateMedals = 2000 },
}

local FREE_SKIN_DROPS: { Drop } = {
	{ kind = "Skin", id = "Cardboard", name = "Cardboard", weight = 30, duplicateMedals = 60 },
	{ kind = "Skin", id = "Scrapyard", name = "Scrapyard", weight = 22, duplicateMedals = 60 },
	{ kind = "Skin", id = "Wooden", name = "Wooden", weight = 16, duplicateMedals = 60 },
	{ kind = "Skin", id = "Brick", name = "Brick", weight = 11, duplicateMedals = 80 },
	{ kind = "Skin", id = "Pencil", name = "Pencil", weight = 8, duplicateMedals = 80 },
	{ kind = "Skin", id = "Garden", name = "Garden", weight = 5, duplicateMedals = 120 },
	{ kind = "Skin", id = "Snow", name = "Snow", weight = 3.5, duplicateMedals = 120 },
	{ kind = "Skin", id = "Burger", name = "Burger", weight = 2.5, duplicateMedals = 200 },
	{ kind = "Skin", id = "Roadwork", name = "Roadwork", weight = 1.5, duplicateMedals = 200 },
	{ kind = "Skin", id = "Bumper", name = "Bumper", weight = 1, duplicateMedals = 400 },
}

local SKIN_DROPS: { Drop } = {
	{ kind = "Skin", id = "Pirate", name = "Pirate", weight = 58, duplicateMedals = 150 },
	{ kind = "Skin", id = "Balloon", name = "Balloon", weight = 25, duplicateMedals = 250 },
	{ kind = "Skin", id = "Pixel", name = "Pixel", weight = 10, duplicateMedals = 500 },
	{ kind = "Skin", id = "Arcade", name = "Arcade", weight = 5, duplicateMedals = 900 },
	{ kind = "Skin", id = "Dragon", name = "Dragon", weight = 2, duplicateMedals = 2000 },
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
	{ kind = "Medals", id = "Medals5", name = "5 Medals", weight = 35, amount = 5 },
	{ kind = "Medals", id = "Medals10", name = "10 Medals", weight = 25, amount = 10 },
	{ kind = "Medals", id = "Medals15", name = "15 Medals", weight = 12, amount = 15 },
	{ kind = "Medals", id = "Medals20", name = "20 Medals", weight = 15, amount = 20 },
	{ kind = "WeaponXp", id = "Xp250", name = "250 Weapon XP", weight = 13, amount = 250 },
}

local PURPLE_DROPS: { Drop } = {
	{ kind = "Medals", id = "Medals15", name = "15 Medals", weight = 30, amount = 15 },
	{ kind = "Medals", id = "Medals25", name = "25 Medals", weight = 22, amount = 25 },
	{ kind = "Medals", id = "Medals50", name = "50 Medals", weight = 8, amount = 50 },
	{ kind = "Medals", id = "Medals35", name = "35 Medals", weight = 17, amount = 35 },
	{ kind = "WeaponXp", id = "Xp500", name = "500 Weapon XP", weight = 18, amount = 500 },
	{ kind = "Explosion", id = "GalaxyGulp", name = "Galaxy Gulp", weight = 5, duplicateMedals = 25 },
}

-- In wheel order, clockwise from the top: the reveal wheel lands on the slice the server rolled.
local WHEEL_DROPS: { Drop } = {
	{ kind = "Medals", id = "Medals5", name = "5 Medals", weight = 22, amount = 5 },
	{ kind = "Medals", id = "Medals20", name = "20 Medals", weight = 15, amount = 20 },
	{ kind = "Medals", id = "Medals10", name = "10 Medals", weight = 18, amount = 10 },
	{ kind = "WeaponXp", id = "Xp250", name = "250 Weapon XP", weight = 14, amount = 250 },
	{ kind = "Medals", id = "Medals15", name = "15 Medals", weight = 12, amount = 15 },
	{ kind = "Medals", id = "Medals50", name = "50 Medals", weight = 8, amount = 50 },
	{ kind = "Medals", id = "Medals25", name = "25 Medals", weight = 8, amount = 25 },
	{ kind = "Medals", id = "Medals125", name = "125 Medals", weight = 3, amount = 125 },
}

-- Cosmetic crates (skins, blasts) cost more and turn up less; the Weapons Crate is cheap and common, since a weapon
-- the player already has still pays weapon XP.
local COSMETIC_PACKS: { Pack } = {
	{ count = 1, medals = 150 },
	{ count = 10, medals = 1350 },
}
local WEAPON_PACKS: { Pack } = {
	{ count = 1, medals = 30 },
	{ count = 10, medals = 270 },
}

CrateConfig.Crates = {
	War = {
		id = "War",
		name = "War Crate",
		order = 6,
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
		order = 5,
		enabled = true,
		packs = WEAPON_PACKS,
		drops = FREE_WEAPON_DROPS,
	},
	FreeExplosion = {
		id = "FreeExplosion",
		name = "Blast Crate",
		order = 3,
		enabled = true,
		packs = COSMETIC_PACKS,
		drops = FREE_EXPLOSION_DROPS,
	},
	Explosion = {
		id = "Explosion",
		name = "Premium Blast Crate",
		order = 4,
		enabled = true,
		packs = {
			{ count = 1, product = "ExplosionCrate1", robux = 99 },
			{ count = 10, product = "ExplosionCrate10", robux = 899 },
			{ count = 100, product = "ExplosionCrate100", robux = 7999 },
		},
		drops = EXPLOSION_DROPS,
	},
	FreeSkin = {
		id = "FreeSkin",
		name = "Skin Crate",
		order = 1,
		enabled = true,
		packs = COSMETIC_PACKS,
		drops = FREE_SKIN_DROPS,
	},
	Skin = {
		id = "Skin",
		name = "Premium Skin Crate",
		order = 2,
		enabled = true,
		packs = {
			{ count = 1, product = "SkinCrate1", robux = 99 },
			{ count = 10, product = "SkinCrate10", robux = 899 },
			{ count = 100, product = "SkinCrate100", robux = 7999 },
		},
		drops = SKIN_DROPS,
	},
} :: { [string]: Crate }

-- The level 2 reward, which the lobby guide has a new player open: always the Scrapyard skin.
local LEVEL_UP_DROPS: { Drop } = {
	{ kind = "Skin", id = "Scrapyard", name = "Scrapyard", weight = 1, duplicateMedals = 10 },
}

-- Won by beating the Rookie Bot the first time, opened in the lobby guide: always Popcorn Party.
local VICTORY_DROPS: { Drop } = {
	{ kind = "Weapon", id = "PopcornParty", name = "Popcorn Party", weight = 1, duplicateXp = 250 },
}

-- The Training Chest, paid for finishing the lobby guide: exactly one Skin Crate's worth, which it then has them
-- spend.
local MEDAL_BAG_DROPS: { Drop } = {
	-- Exactly one Skin Crate's price (COSMETIC_PACKS), which the lobby guide has the player spend on their first.
	{ kind = "Medals", id = "Medals150", name = "150 Medals", weight = 1, amount = 150 },
}

-- Unopened reward items, keyed by the id stored in profile Items.
CrateConfig.Items = {
	SkinTicket = { name = "Skin Ticket", blurb = "Free skins!", order = 1, opener = "SkinTicket" },
	PickCard = { name = "Pick Any Card", blurb = "Pick 1 of 3 cards", order = 2, opener = "PickCard" },
	CoinGacha = { name = "Medal Ball Gacha", blurb = "Random medal ball", order = 3, opener = "CoinGacha" },
	CardboardCrate = { name = "Cardboard Crate", blurb = "A little surprise!", order = 4, opener = "Drops", drops = CARDBOARD_DROPS },
	WeaponCrate = { name = "Weapon Crate", blurb = "Free weapon XP!", order = 5, opener = "Drops", drops = WEAPON_XP_DROPS },
	WheelSpin = { name = "Wheel Spin", blurb = "Spin to win!", order = 6, opener = "Drops", drops = WHEEL_DROPS },
	PurplePack = { name = "Purple Pack", blurb = "Super cool!", order = 7, opener = "Drops", drops = PURPLE_DROPS },
	ExplosionCrate = { name = "Effect Crate", blurb = "Free effect!", order = 8, opener = "Drops", drops = FREE_EXPLOSION_DROPS },
	LevelUpCrate = { name = "Level Up Crate", blurb = "A new tank skin!", order = 9, opener = "Drops", drops = LEVEL_UP_DROPS },
	VictoryCrate = { name = "Victory Crate", blurb = "A new weapon!", order = 10, opener = "Drops", drops = VICTORY_DROPS },
	MedalBag = { name = "Training Chest", blurb = "Your graduation prize!", order = 11, opener = "Drops", drops = MEDAL_BAG_DROPS },
} :: { [string]: Item }

-- Shown once to a new player as five crate rolls. Rigged on purpose: everyone gets the same level-0
-- weapons, which are already unlocked, so the reveal only presents them.
CrateConfig.Starter = {
	id = "Starter",
	name = "Starter Crates",
	weapons = { "PopShot", "TripleScoop", "TickTock", "KittyLitter", "DonutDash" },
	-- Reveal tier per weapon (Common, Rare, Epic, Legendary); unlisted ones show as Common.
	revealTiers = { KittyLitter = "Rare", DonutDash = "Epic" } :: { [string]: string },
	delaySeconds = 4,
}

-- Each duplicate from one of these crates fills its meter by one; a full meter lets the player pick any item from
-- that crate they do not have yet. Duplicates still pay their duplicateMedals. Shown with the odds before buying.
CrateConfig.DupeMeter = { FreeSkin = 5, FreeExplosion = 5, Skin = 5, Explosion = 5 } :: { [string]: number }

-- A skin ticket rolls the Skin Crate odds over the paid skins the player does not own yet.
CrateConfig.SkinTicketCrate = "Skin"
-- Paid when a skin ticket is opened by a player who owns every paid skin.
CrateConfig.SkinTicketFallbackMedals = 250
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
