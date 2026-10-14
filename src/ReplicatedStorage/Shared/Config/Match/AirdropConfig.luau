--!strict
-- Airdrops: now and then a jet flies over the arena and parachutes a crate onto the ground. Whoever shoots through it
-- or drives into it gets what is inside: a weapon for this match, health or armor.

-- "Weapon", "Health" or "Armor".
export type Contents = string

local AirdropConfig = {
	-- No drop before this round; then each round has this chance of one, while fewer than MaxActive crates are down.
	FirstRound = 2,
	Chance = 0.35,
	MaxActive = 2,
	-- Rounds a crate stays: one dropped at the start of round 4 is gone once round 6 has been played. No crate drops
	-- once Sudden Death has begun (RoundConfig.SuddenDeath), and an Armor crate then gives health.
	Lifetime = 3,
	-- How likely each kind of crate is.
	Weights = { Weapon = 50, Health = 30, Armor = 20 } :: { [Contents]: number },
	-- Contents kept in this order (labels, commands).
	Order = { "Weapon", "Health", "Armor" } :: { Contents },
	-- A shell passing within Radius of the crate's centre, or a tank driving within Reach of it, collects it.
	Radius = 5,
	Reach = 7,
	-- Crates rest on the ground and are kept this far from the map edges, tanks (and the space in front of their
	-- barrels) and other objects.
	EdgeMargin = 30,
	TankClearance = 20,
	-- Health: this share of the collector's max health. Armor: this share of its max armor (never past the max).
	HealFraction = 0.25,
	ArmorFraction = 0.5,
	-- An Armor crate also fills the collector's fuel back up, so driving out to grab it never strands them.
	ArmorRefuels = true,
	-- Weapon: shots given of a limited weapon the collector has none of. A rarity is picked by these weights among
	-- those with such a weapon, then one of its weapons; paid (War Crate) weapons can drop too.
	WeaponUses = 1,
	RarityWeights = { Common = 40, Uncommon = 30, Rare = 18, Epic = 8, Legendary = 3, Mythic = 1 } :: { [string]: number },
	IncludePaid = true,
	-- Looks: the crate model (ReplicatedStorage.Assets.AirdropCrates.<Crate>), the word over it and its colour.
	Looks = {
		Weapon = { Crate = "WeaponCrate", Label = "WEAPON", Color = Color3.fromRGB(255, 190, 60) },
		Health = { Crate = "NormalCrate", Label = "HEALTH", Color = Color3.fromRGB(90, 230, 120) },
		Armor = { Crate = "BlastCrate", Label = "ARMOR", Color = Color3.fromRGB(90, 180, 255) },
	} :: { [Contents]: { Crate: string, Label: string, Color: Color3 } },
	-- Drawn crate size (its longest side, studs) and the jet (WeaponModels.WarthogRun) that brings it. A landed crate
	-- sends up a beam of its colour this tall and wide, this see-through, so it is easy to spot.
	CrateStuds = 15,
	Beacon = { Height = 70, Width = 1.6, Transparency = 0.55 },
	PlaneStuds = 38,
	-- The jet comes in from Approach studs before the crate's spot and crosses this high over the highest ground, at
	-- this speed (studs a second), releasing the crate over its spot; the crate drops free for Freefall seconds, then
	-- sinks under its parachute at FallSpeed and settles for Settle seconds (Util/Match/Airdrop works the timing out).
	Approach = 260,
	PlaneAbove = 70,
	PlaneSpeed = 140,
	Freefall = 0.4,
	FallSpeed = 32,
	Settle = 0.6,
	-- A crate dropped between rounds holds the next turn until it has landed, plus this long, so it never eats a
	-- player's turn or crosses a shot.
	PausePad = 0.5,
	-- A crate dropped this recently (seconds) is shown arriving; older ones (a resync) just appear.
	ShowArrivalSeconds = 6,
}

return AirdropConfig
