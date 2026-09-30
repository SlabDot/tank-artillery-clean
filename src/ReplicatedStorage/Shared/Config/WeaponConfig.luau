--!strict

export type Effect = "Carve" | "Mound"

export type Weapon = {
	id: string,
	name: string,
	blurb: string,
	damage: number,
	radius: number,
	-- Ground removed, or for a "Mound" weapon the radius of dirt added.
	crater: number,
	speedMul: number,
	-- Shots per round; nil means unlimited.
	ammo: number?,
	effect: Effect?,
	bounces: number?,
	-- Fraction of speed kept after each bounce.
	bounceKeep: number?,
}

local WeaponConfig = {}

WeaponConfig.Default = "Shell"
WeaponConfig.Order = { "Shell", "HeavyShell", "Digger", "RubberDuck", "DirtMound", "BigOops" }

-- A bounce slower than this just pops where it lands.
WeaponConfig.BounceMinSpeed = 30
-- A bouncing shell restarts this far above the ground so it does not re-hit the spot it left.
WeaponConfig.BounceLift = 0.75

WeaponConfig.Weapons = {
	Shell = {
		id = "Shell",
		name = "Shell",
		blurb = "Reliable and unlimited.",
		damage = 34,
		radius = 12,
		crater = 9,
		speedMul = 1,
		ammo = nil,
	},
	HeavyShell = {
		id = "HeavyShell",
		name = "Heavy Shell",
		blurb = "A bigger blast, but slower and scarce.",
		damage = 60,
		radius = 17,
		crater = 14,
		speedMul = 0.85,
		ammo = 3,
	},
	Digger = {
		id = "Digger",
		name = "Digger",
		blurb = "Carves out a huge crater and barely hurts. Bury a rival or drop their cover.",
		damage = 8,
		radius = 10,
		crater = 22,
		speedMul = 1,
		ammo = 2,
	},
	RubberDuck = {
		id = "RubberDuck",
		name = "Rubber Duck",
		blurb = "Squeak. Bounces twice before it pops. Nobody respects the duck, until it lands in their lap.",
		damage = 26,
		radius = 11,
		crater = 6,
		speedMul = 0.9,
		ammo = 3,
		bounces = 2,
		bounceKeep = 0.6,
	},
	DirtMound = {
		id = "DirtMound",
		name = "Dirt Mound",
		blurb = "Delivers one free hill. Build a wall, or leave a rival stranded on a very tall pedestal.",
		damage = 4,
		radius = 8,
		crater = 15,
		speedMul = 1,
		ammo = 2,
		effect = "Mound",
	},
	BigOops = {
		id = "BigOops",
		name = "Big Oops",
		blurb = "One per match. The blast radius is not a suggestion. Please fire it far away from yourself.",
		damage = 72,
		radius = 30,
		crater = 24,
		speedMul = 0.7,
		ammo = 1,
	},
} :: { [string]: Weapon }

return WeaponConfig
