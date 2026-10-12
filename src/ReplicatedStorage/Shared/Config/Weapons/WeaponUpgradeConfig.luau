--!strict
export type Level = { xp: number, product: string?, robux: number? }
-- trail: the colours of the extra streak every shell of a weapon with this many stars leaves.
export type Star = { xp: number, medals: number, trail: { Color3 } }

-- The designer's per-level numbers. A shot scales the weapon's tuned WeaponConfig values by level n over level 1,
-- so the blast and spread columns set growth, not studs. spreadKey names the tune value that spread widens.
export type Stats = { damage: { number }, blast: { number }, spread: { number }, spreadKey: string? }

local WeaponUpgradeConfig = {}

WeaponUpgradeConfig.MaxLevel = 4

-- Index = weapon level. xp is the weapon's total XP (1 per point of damage it deals) needed before
-- the player can upgrade to that level on the Weapons panel. The same for every weapon.
-- product (a DevProducts key) skips the XP for Robux; robux is the price shown until it has an id.
WeaponUpgradeConfig.Levels = {
	{ xp = 0 },
	{ xp = 500, product = "WeaponUpgrade2", robux = 399 },
	{ xp = 6000, product = "WeaponUpgrade3", robux = 899 },
	{ xp = 18000, product = "WeaponUpgrade4", robux = 1499 },
} :: { Level }

-- Ascending a max-level weapon: star n needs the weapon's total XP to reach xp, then costs medals. Stars add no power,
-- only looks (shell trail, card frame), so they can run long without hurting matchmaking.
WeaponUpgradeConfig.Stars = {
	{ xp = 30000, medals = 500, trail = { Color3.fromRGB(255, 226, 120), Color3.fromRGB(255, 170, 40) } },
	{
		xp = 50000,
		medals = 1500,
		trail = {
			Color3.fromRGB(255, 80, 80),
			Color3.fromRGB(255, 220, 60),
			Color3.fromRGB(80, 230, 120),
			Color3.fromRGB(70, 160, 255),
			Color3.fromRGB(190, 110, 255),
		},
	},
	{
		xp = 80000,
		medals = 4000,
		trail = { Color3.fromRGB(255, 240, 160), Color3.fromRGB(255, 120, 30), Color3.fromRGB(200, 30, 60) },
	},
} :: { Star }

-- Doomsday, WarthogRun, SteelStampede, BunkerBuster and Skybreaker are the War Crate weapons.
WeaponUpgradeConfig.Stats = {
	PopShot = { damage = { 40, 43, 45, 48 }, blast = { 6, 7, 7, 8 }, spread = { 0, 0, 0, 0 } },
	TripleScoop = { damage = { 51, 56, 61, 66 }, blast = { 4, 5, 5, 6 }, spread = { 12, 12, 16, 20 }, spreadKey = "spread" },
	TickTock = { damage = { 48, 51, 55, 58 }, blast = { 8, 9, 9, 10 }, spread = { 0, 0, 0, 0 } },
	KittyLitter = { damage = { 55, 58, 61, 64 }, blast = { 3, 4, 4, 5 }, spread = { 16, 16, 20, 24 }, spreadKey = "spreadSpeed" },
	DonutDash = { damage = { 46, 49, 52, 55 }, blast = { 5, 6, 6, 7 }, spread = { 0, 0, 0, 0 } },
	DragonSneeze = { damage = { 56, 61, 65, 70 }, blast = { 4, 5, 5, 6 }, spread = { 10, 10, 14, 18 }, spreadKey = "halfAngle" },
	BubbleTrouble = { damage = { 36, 38, 40, 42 }, blast = { 5, 6, 6, 7 }, spread = { 14, 14, 18, 22 } },
	YoYo = { damage = { 48, 51, 54, 57 }, blast = { 5, 6, 6, 7 }, spread = { 0, 0, 0, 0 } },
	PopcornParty = { damage = { 50, 55, 60, 65 }, blast = { 3, 4, 4, 5 }, spread = { 18, 18, 22, 26 } },
	SproutScout = { damage = { 30, 32, 34, 36 }, blast = { 4, 5, 5, 6 }, spread = { 12, 12, 16, 20 } },
	BloomBoom = { damage = { 60, 64, 68, 72 }, blast = { 9, 10, 10, 12 }, spread = { 0, 0, 0, 0 } },
	KnockKnock = { damage = { 54, 57, 59, 62 }, blast = { 6, 7, 7, 8 }, spread = { 0, 0, 0, 0 } },
	PorcuPop = { damage = { 64, 69, 75, 80 }, blast = { 3, 4, 4, 5 }, spread = { 16, 16, 20, 24 }, spreadKey = "range" },
	ZippyZipper = { damage = { 60, 64, 68, 72 }, blast = { 4, 5, 5, 6 }, spread = { 12, 12, 16, 20 }, spreadKey = "step" },
	PencilPop = { damage = { 68, 72, 76, 80 }, blast = { 2, 3, 3, 4 }, spread = { 0, 0, 0, 0 } },
	GooBoo = { damage = { 48, 51, 54, 57 }, blast = { 8, 9, 9, 11 }, spread = { 0, 0, 0, 0 } },
	DirtShark = { damage = { 56, 59, 63, 66 }, blast = { 6, 7, 7, 9 }, spread = { 0, 0, 0, 0 } },
	BubblegumBoom = { damage = { 52, 55, 57, 60 }, blast = { 9, 10, 10, 12 }, spread = { 0, 0, 0, 0 } },
	DuckDrop = { damage = { 60, 65, 70, 75 }, blast = { 6, 7, 7, 8 }, spread = { 12, 12, 16, 20 }, spreadKey = "spacing" },
	SpringChicken = { damage = { 68, 72, 76, 80 }, blast = { 6, 7, 7, 9 }, spread = { 0, 0, 0, 0 } },
	CookieCrumble = { damage = { 60, 63, 65, 68 }, blast = { 4, 5, 5, 6 }, spread = { 14, 14, 18, 22 }, spreadKey = "spacing" },
	UnicornDart = { damage = { 68, 72, 76, 80 }, blast = { 3, 4, 4, 5 }, spread = { 0, 0, 0, 0 } },
	PuppyPatrol = { damage = { 42, 45, 47, 50 }, blast = { 4, 5, 5, 6 }, spread = { 12, 12, 16, 20 } },
	WheelieTrio = { damage = { 63, 67, 71, 75 }, blast = { 5, 6, 6, 7 }, spread = { 12, 12, 16, 20 } },
	StompStack = { damage = { 64, 68, 72, 76 }, blast = { 8, 9, 9, 11 }, spread = { 0, 0, 0, 0 } },
	CrayonRain = { damage = { 72, 76, 80, 84 }, blast = { 3, 4, 4, 5 }, spread = { 20, 20, 26, 32 }, spreadKey = "spread" },
	ZapBug = { damage = { 65, 69, 73, 77 }, blast = { 4, 5, 5, 6 }, spread = { 0, 0, 0, 0 } },
	PiggyPlunge = { damage = { 66, 71, 75, 80 }, blast = { 10, 11, 11, 13 }, spread = { 0, 0, 0, 0 } },
	SpaceSnacks = { damage = { 84, 88, 92, 96 }, blast = { 5, 6, 6, 7 }, spread = { 18, 18, 24, 30 }, spreadKey = "spacing" },
	SpookySurprise = { damage = { 80, 84, 88, 92 }, blast = { 11, 12, 12, 14 }, spread = { 0, 0, 0, 0 } },
	Doomsday = { damage = { 88, 92, 96, 100 }, blast = { 10, 11, 11, 12 }, spread = { 0, 0, 0, 0 } },
	WarthogRun = { damage = { 80, 85, 90, 95 }, blast = { 4, 5, 5, 6 }, spread = { 20, 20, 24, 28 }, spreadKey = "spacing" },
	SteelStampede = { damage = { 72, 78, 84, 90 }, blast = { 3, 4, 4, 5 }, spread = { 0, 0, 0, 0 } },
	BunkerBuster = { damage = { 84, 88, 92, 96 }, blast = { 5, 6, 6, 7 }, spread = { 0, 0, 0, 0 } },
	Skybreaker = { damage = { 88, 92, 96, 100 }, blast = { 3, 4, 4, 5 }, spread = { 0, 0, 0, 0 } },
} :: { [string]: Stats }

return WeaponUpgradeConfig
