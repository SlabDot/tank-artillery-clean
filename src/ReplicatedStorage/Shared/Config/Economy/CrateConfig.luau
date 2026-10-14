--!strict
-- Crates bought with Robux or Medals, and the reward items that sit in a profile's Items until opened.
-- Weights need not sum to 100: every roll and every odds label uses weight / total, so the
-- shown odds are always the odds the server rolls. See docs/ECONOMY.md for the rules.

local P = require("@game/ReplicatedStorage/Shared/Config/Economy/DevProducts").Pending
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")

-- "WeaponXp" goes to one random weapon the player has; "Weapon" is any weapon, owned from then on whatever the level.
export type DropKind = "Skin" | "Explosion" | "Sticker" | "Weapon" | "WeaponXp" | "Medals" | "Keys" | "Unknown"

export type Drop = {
	kind: DropKind,
	id: string,
	name: string,
	weight: number,
	amount: number?,
	-- Medals paid instead when the player already has this Skin, Explosion, Sticker or Weapon (by level or by owning it).
	duplicateMedals: number?,
	-- Weapon XP for that weapon instead, when the player already has this Weapon.
	duplicateXp: number?,
	-- A premium item in a Medal crate at a tiny chance: rollable, but never picked from a full dupe meter.
	jackpot: boolean?,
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
	{ kind = "Weapon", id = "SteelStampede", name = "Steel Stampede", weight = 58, duplicateMedals = 100 },
	{ kind = "Weapon", id = "WarthogRun", name = "Warthog Run", weight = 25, duplicateMedals = 150 },
	{ kind = "Weapon", id = "BunkerBuster", name = "Bunker Buster", weight = 10, duplicateMedals = 250 },
	{ kind = "Weapon", id = "Doomsday", name = "Doomsday", weight = 5, duplicateMedals = 400 },
	{ kind = "Weapon", id = "Skybreaker", name = "Skybreaker", weight = 0.5, duplicateMedals = 800 },
}

type WeaponOdds = { [string]: { weight: number, duplicateXp: number } }

-- A free weapon's chance per roll comes from its rarity; the shown odds are each weight over the total.
-- A weapon the player already has levels it up instead.
local FREE_WEAPON_ODDS: WeaponOdds = {
	Common = { weight = 15, duplicateXp = 250 },
	Uncommon = { weight = 6, duplicateXp = 500 },
	Rare = { weight = 0.5, duplicateXp = 1000 },
	Epic = { weight = 0.25, duplicateXp = 1500 },
	Legendary = { weight = 0.1, duplicateXp = 2500 },
	Mythic = { weight = 0.03, duplicateXp = 4000 },
}

-- The Weapons Crate costs more than the Universal Crate's weapon share pays, so its rarer weapons turn up more.
local WEAPON_CRATE_ODDS: WeaponOdds = {
	Common = { weight = 13, duplicateXp = 250 },
	Uncommon = { weight = 6.5, duplicateXp = 500 },
	Rare = { weight = 0.8, duplicateXp = 1000 },
	Epic = { weight = 0.4, duplicateXp = 1500 },
	Legendary = { weight = 0.15, duplicateXp = 2500 },
	Mythic = { weight = 0.05, duplicateXp = 4000 },
}

local FREE_WEAPONS: { { id: string, name: string, rarity: string } } = {
	{ id = "PopShot", name = "Pop Shot", rarity = "Common" },
	{ id = "TripleScoop", name = "Triple Scoop", rarity = "Common" },
	{ id = "TickTock", name = "Tick-Tock", rarity = "Common" },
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
	{ id = "Variety", name = "Variety", rarity = "Epic" },
	{ id = "UnicornDart", name = "Unicorn Dart", rarity = "Legendary" },
	{ id = "KittyLitter", name = "Kitty Litter", rarity = "Legendary" },
	{ id = "PuppyPatrol", name = "Puppy Patrol", rarity = "Legendary" },
	{ id = "ZapBug", name = "Zap Bug", rarity = "Legendary" },
	{ id = "PiggyPlunge", name = "Piggy Plunge", rarity = "Legendary" },
	{ id = "SpaceSnacks", name = "Space Snacks", rarity = "Mythic" },
	{ id = "SpookySurprise", name = "Spooky Surprise", rarity = "Mythic" },
}

local function weaponDrops(oddsByRarity: WeaponOdds): { Drop }
	local drops: { Drop } = {}
	for _, weapon in FREE_WEAPONS do
		local odds = oddsByRarity[weapon.rarity]
		table.insert(drops, {
			kind = "Weapon",
			id = weapon.id,
			name = weapon.name,
			weight = odds.weight,
			duplicateXp = odds.duplicateXp,
		})
	end
	return drops
end

local FREE_WEAPON_DROPS = weaponDrops(FREE_WEAPON_ODDS)
local WEAPON_CRATE_DROPS = weaponDrops(WEAPON_CRATE_ODDS)

local FREE_EXPLOSION_DROPS: { Drop } = {
	{ kind = "Explosion", id = "ClassicKaboom", name = "Classic Kaboom", weight = 45, duplicateMedals = 15 },
	{ kind = "Explosion", id = "BubbleBurst", name = "Bubble Burst", weight = 28, duplicateMedals = 15 },
	{ kind = "Explosion", id = "SlimeSplash", name = "Slime Splash", weight = 15, duplicateMedals = 15 },
	{ kind = "Explosion", id = "FrostyFizzle", name = "Frosty Fizzle", weight = 7, duplicateMedals = 25 },
	{ kind = "Explosion", id = "PetalPop", name = "Petal Pop", weight = 3, duplicateMedals = 40 },
	{ kind = "Explosion", id = "PartyPoof", name = "Party Poof", weight = 0.5, duplicateMedals = 75 },
}

local EXPLOSION_DROPS: { Drop } = {
	{ kind = "Explosion", id = "GalaxyGulp", name = "Galaxy Gulp", weight = 58, duplicateMedals = 25 },
	{ kind = "Explosion", id = "DragonHiccup", name = "Dragon Hiccup", weight = 30, duplicateMedals = 40 },
	{ kind = "Explosion", id = "JackpotJamboree", name = "Jackpot Jamboree", weight = 10, duplicateMedals = 60 },
	{ kind = "Explosion", id = "RoyalCatastrophe", name = "Royal Catastrophe", weight = 0.5, duplicateMedals = 200 },
}

local FREE_SKIN_DROPS: { Drop } = {
	{ kind = "Skin", id = "Cardboard", name = "Cardboard", weight = 30, duplicateMedals = 15 },
	{ kind = "Skin", id = "Scrapyard", name = "Scrapyard", weight = 22, duplicateMedals = 15 },
	{ kind = "Skin", id = "Wooden", name = "Wooden", weight = 16, duplicateMedals = 15 },
	{ kind = "Skin", id = "Brick", name = "Brick", weight = 11, duplicateMedals = 15 },
	{ kind = "Skin", id = "Pencil", name = "Pencil", weight = 8, duplicateMedals = 15 },
	{ kind = "Skin", id = "Garden", name = "Garden", weight = 5, duplicateMedals = 25 },
	{ kind = "Skin", id = "Snow", name = "Snow", weight = 3.5, duplicateMedals = 25 },
	{ kind = "Skin", id = "Burger", name = "Burger", weight = 2.5, duplicateMedals = 40 },
	{ kind = "Skin", id = "Roadwork", name = "Roadwork", weight = 1.5, duplicateMedals = 40 },
	{ kind = "Skin", id = "Bumper", name = "Bumper", weight = 1, duplicateMedals = 75 },
}

local SKIN_DROPS: { Drop } = {
	{ kind = "Skin", id = "Pirate", name = "Pirate", weight = 58, duplicateMedals = 25 },
	{ kind = "Skin", id = "Balloon", name = "Balloon", weight = 25, duplicateMedals = 40 },
	{ kind = "Skin", id = "Pixel", name = "Pixel", weight = 10, duplicateMedals = 60 },
	{ kind = "Skin", id = "Arcade", name = "Arcade", weight = 5, duplicateMedals = 100 },
	{ kind = "Skin", id = "Dragon", name = "Dragon", weight = 0.5, duplicateMedals = 200 },
}

-- The Medal crates' jackpot: each also holds its Robux crate's premium items at a tiny chance, so a player who only
-- grinds Medals can still land one. A copy of a premium drop with its jackpot weight; weights are against the Medal
-- crate's own total (Weapons ~82, Skin ~100, Blast ~98.5), so 0.1 is about 1 in 1,000 crates.
local function jackpot(premium: { Drop }, weights: { [string]: number }): { Drop }
	local drops: { Drop } = {}
	for _, drop in premium do
		local weight = weights[drop.id]
		if weight then
			table.insert(drops, {
				kind = drop.kind,
				id = drop.id,
				name = drop.name,
				weight = weight,
				duplicateMedals = drop.duplicateMedals,
				jackpot = true,
			})
		end
	end
	return drops
end

local function withJackpot(base: { Drop }, extra: { Drop }): { Drop }
	local drops = table.clone(base)
	table.move(extra, 1, #extra, #drops + 1, drops)
	return drops
end

-- About 1 in 500 Weapons Crates holds a War weapon (Skybreaker alone about 1 in 17,000).
local WEAPON_JACKPOT = jackpot(WAR_DROPS, {
	SteelStampede = 0.08,
	WarthogRun = 0.04,
	BunkerBuster = 0.02,
	Doomsday = 0.01,
	Skybreaker = 0.005,
})
-- About 1 in 330 Skin Crates holds a premium skin; about 1 in 350 Blast Crates a premium explosion.
local SKIN_JACKPOT = jackpot(SKIN_DROPS, { Pirate = 0.15, Balloon = 0.08, Pixel = 0.04, Arcade = 0.02, Dragon = 0.005 })
local EXPLOSION_JACKPOT = jackpot(EXPLOSION_DROPS, {
	GalaxyGulp = 0.15,
	DragonHiccup = 0.08,
	JackpotJamboree = 0.04,
	RoyalCatastrophe = 0.005,
})

-- Weapon XP lands on a random weapon the player already has, so the crate never skips an unlock level.
local WEAPON_XP_DROPS: { Drop } = {
	{ kind = "WeaponXp", id = "Xp250", name = "250 Weapon XP", weight = 50, amount = 250 },
	{ kind = "WeaponXp", id = "Xp500", name = "500 Weapon XP", weight = 30, amount = 500 },
	{ kind = "WeaponXp", id = "Xp1000", name = "1,000 Weapon XP", weight = 15, amount = 1000 },
	{ kind = "WeaponXp", id = "Xp2500", name = "2,500 Weapon XP", weight = 5, amount = 2500 },
}

-- Every sticker that isn't free, weighted by its tier; a duplicate pays Medals.
local STICKER_ODDS: { [string]: { weight: number, duplicateMedals: number } } = {
	Common = { weight = 20, duplicateMedals = 8 },
	Rare = { weight = 10, duplicateMedals = 15 },
	Epic = { weight = 4, duplicateMedals = 30 },
	Legendary = { weight = 1, duplicateMedals = 60 },
}
local STICKER_DROPS: { Drop } = {}
for _, sticker in StickerConfig.List do
	local odds = STICKER_ODDS[sticker.tier]
	if odds and not sticker.free then
		table.insert(STICKER_DROPS, {
			kind = "Sticker",
			id = sticker.id,
			name = sticker.name,
			weight = odds.weight,
			duplicateMedals = odds.duplicateMedals,
		})
	end
end

-- A copy of `drops` whose weights add up to `share`. `flatten` below 1 evens the odds out, so the rare drops in the
-- list turn up more often (weight ^ flatten before scaling).
local function scaled(drops: { Drop }, share: number, flatten: number): { Drop }
	local total = 0
	for _, drop in drops do
		total += drop.weight ^ flatten
	end
	local copies: { Drop } = {}
	for _, drop in drops do
		local copy = table.clone(drop)
		copy.weight = drop.weight ^ flatten / total * share
		table.insert(copies, copy)
	end
	return copies
end

local function comma(amount: number): string
	local text = tostring(amount)
	return if amount >= 1000 then `{text:sub(1, -4)},{text:sub(-3)}` else text
end

-- { amount, weight } rows. Every tier's weights add up to 100, so each weight reads as a percentage.
type UniversalTier = {
	medals: { { number } },
	xp: { { number } },
	items: { Skin: number, Explosion: number, Sticker: number, Weapon: number },
	flatten: number,
}

-- The rewards the game hands out most (level road, daily, playtime, mastery, collection): each can hold anything.
-- Higher tiers pay more Medals and weapon XP, hold an item more often, and lean that item toward the rare ones.
local UNIVERSAL_TIERS: { [string]: UniversalTier } = {
	UniversalCrate = {
		medals = { { 10, 22 }, { 20, 18 }, { 40, 8 }, { 100, 2 } },
		xp = { { 250, 18 }, { 500, 10 }, { 1000, 4 } },
		items = { Skin = 6, Explosion = 5, Sticker = 4, Weapon = 3 },
		flatten = 1,
	},
	RareCrate = {
		medals = { { 25, 16 }, { 50, 15 }, { 100, 7 }, { 250, 2 } },
		xp = { { 500, 16 }, { 1000, 9 }, { 2500, 4 } },
		items = { Skin = 10, Explosion = 9, Sticker = 6, Weapon = 6 },
		flatten = 0.75,
	},
	EpicCrate = {
		medals = { { 60, 10 }, { 120, 12 }, { 250, 6 }, { 600, 2 } },
		xp = { { 1000, 14 }, { 2500, 8 }, { 5000, 3 } },
		items = { Skin = 15, Explosion = 12, Sticker = 8, Weapon = 10 },
		flatten = 0.5,
	},
	LegendaryCrate = {
		medals = { { 150, 4 }, { 300, 10 }, { 600, 5 }, { 1500, 1 } },
		xp = { { 2500, 12 }, { 5000, 6 }, { 10000, 2 } },
		items = { Skin = 20, Explosion = 15, Sticker = 10, Weapon = 15 },
		flatten = 0.3,
	},
}

local function universalDrops(tier: UniversalTier): { Drop }
	local drops: { Drop } = {}
	for _, row in tier.medals do
		local amount = row[1]
		table.insert(drops, { kind = "Medals", id = `Medals{amount}`, name = `{comma(amount)} Medals`, weight = row[2], amount = amount })
	end
	for _, row in tier.xp do
		local amount = row[1]
		table.insert(drops, { kind = "WeaponXp", id = `Xp{amount}`, name = `{comma(amount)} Weapon XP`, weight = row[2], amount = amount })
	end
	for _, list in {
		scaled(FREE_SKIN_DROPS, tier.items.Skin, tier.flatten),
		scaled(FREE_EXPLOSION_DROPS, tier.items.Explosion, tier.flatten),
		scaled(STICKER_DROPS, tier.items.Sticker, tier.flatten),
		scaled(FREE_WEAPON_DROPS, tier.items.Weapon, tier.flatten),
	} do
		table.move(list, 1, #list, #drops + 1, drops)
	end
	return drops
end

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

-- The playtime gift's wheel, in wheel order: almost always a few Medals, with a weapon now and then and a Legendary
-- one in ten thousand to chase.
local LUCKY_WHEEL_DROPS: { Drop } = {
	{ kind = "Medals", id = "Medals5", name = "5 Medals", weight = 32, amount = 5 },
	{ kind = "Weapon", id = "DragonSneeze", name = "Dragon Sneeze", weight = 3, duplicateXp = 500 },
	{ kind = "Medals", id = "Medals8", name = "8 Medals", weight = 22, amount = 8 },
	{ kind = "WeaponXp", id = "Xp250", name = "250 Weapon XP", weight = 10, amount = 250 },
	{ kind = "Medals", id = "Medals6", name = "6 Medals", weight = 25, amount = 6 },
	{ kind = "Weapon", id = "BubbleTrouble", name = "Bubble Trouble", weight = 1, duplicateXp = 1000 },
	{ kind = "Medals", id = "Medals10", name = "10 Medals", weight = 7, amount = 10 },
	{ kind = "Weapon", id = "UnicornDart", name = "Unicorn Dart", weight = 0.01, duplicateXp = 2500 },
}

-- Cosmetic crates (skins, blasts) cost more and turn up less; the Weapons Crate costs a little less, since a weapon the
-- player already has still pays weapon XP.
local COSMETIC_PACKS: { Pack } = {
	{ count = 1, medals = 150 },
	{ count = 10, medals = 1350 },
}
local WEAPON_PACKS: { Pack } = {
	{ count = 1, medals = 100 },
	{ count = 10, medals = 900 },
}

CrateConfig.Crates = {
	War = {
		id = "War",
		name = "War Crate",
		order = 2,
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
		order = 1,
		enabled = true,
		packs = WEAPON_PACKS,
		drops = withJackpot(WEAPON_CRATE_DROPS, WEAPON_JACKPOT),
	},
	FreeExplosion = {
		id = "FreeExplosion",
		name = "Blast Crate",
		order = 5,
		enabled = true,
		packs = COSMETIC_PACKS,
		drops = withJackpot(FREE_EXPLOSION_DROPS, EXPLOSION_JACKPOT),
	},
	Explosion = {
		id = "Explosion",
		name = "Premium Blast Crate",
		order = 6,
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
		order = 3,
		enabled = true,
		packs = COSMETIC_PACKS,
		drops = withJackpot(FREE_SKIN_DROPS, SKIN_JACKPOT),
	},
	Skin = {
		id = "Skin",
		name = "Premium Skin Crate",
		order = 4,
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
	LuckyWheel = { name = "Lucky Wheel", blurb = "Spin for a Legendary!", order = 12, opener = "Drops", drops = LUCKY_WHEEL_DROPS },
	PickCardMini = { name = "Pick Any Card", blurb = "Pick 1 of 3 cards", order = 13, opener = "PickCard" },
	UniversalCrate = {
		name = "Universal Crate",
		blurb = "Anything can be inside!",
		order = 14,
		opener = "Drops",
		drops = universalDrops(UNIVERSAL_TIERS.UniversalCrate),
	},
	RareCrate = {
		name = "Rare Crate",
		blurb = "Anything inside, and more of it!",
		order = 15,
		opener = "Drops",
		drops = universalDrops(UNIVERSAL_TIERS.RareCrate),
	},
	EpicCrate = {
		name = "Epic Crate",
		blurb = "Big rewards, rare items!",
		order = 16,
		opener = "Drops",
		drops = universalDrops(UNIVERSAL_TIERS.EpicCrate),
	},
	LegendaryCrate = {
		name = "Legendary Crate",
		blurb = "Huge rewards, the rarest items!",
		order = 17,
		opener = "Drops",
		drops = universalDrops(UNIVERSAL_TIERS.LegendaryCrate),
	},
} :: { [string]: Item }

-- Shown once to a new player as five crate rolls. Rigged on purpose: everyone gets the same level-0
-- weapons, which are already unlocked, so the reveal only presents them.
CrateConfig.Starter = {
	id = "Starter",
	name = "Starter Crates",
	weapons = { "PopShot", "TripleScoop", "TickTock", "YoYo", "DonutDash" },
	-- Reveal tier per weapon (Common, Rare, Epic, Legendary); unlisted ones show as Common.
	revealTiers = { YoYo = "Rare", DonutDash = "Epic" } :: { [string]: string },
	delaySeconds = 4,
}

-- Each duplicate from one of these crates fills its meter by one; a full meter lets the player pick any item from
-- that crate they do not have yet. Duplicates still pay their duplicateMedals. Shown with the odds before buying.
-- Empty turns the meter off everywhere; saved counts are kept for if it comes back.
CrateConfig.DupeMeter = {} :: { [string]: number }

-- A cosmetic duplicate sometimes pays a timed 2x XP boost (RewardsConfig.XpBoost) instead of its Medals, lasting
-- SecondsPerMedal for each Medal it would have paid, kept between MinSeconds and MaxSeconds.
CrateConfig.DuplicateXpBoost = { Chance = 0.35, SecondsPerMedal = 12, MinSeconds = 300, MaxSeconds = 1800 }

-- A skin ticket has SkinTicketChance of a paid skin the player does not own yet, rolled with the SkinTicketCrate odds;
-- otherwise it opens one SkinTicketConsolationCrate.
CrateConfig.SkinTicketCrate = "Skin"
CrateConfig.SkinTicketChance = 0.2
CrateConfig.SkinTicketConsolationCrate = "FreeSkin"
-- Paid when a skin ticket is opened by a player who owns every paid skin.
CrateConfig.SkinTicketFallbackMedals = 100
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
