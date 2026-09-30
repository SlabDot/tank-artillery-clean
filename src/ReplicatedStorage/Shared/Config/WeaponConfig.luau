--!strict

export type Weapon = {
	id: string,
	name: string,
	blurb: string,
	damage: number,
	radius: number,
	crater: number,
	speedMul: number,
	-- Shots per round; nil means unlimited.
	ammo: number?,
}

local WeaponConfig = {}

WeaponConfig.Default = "Shell"
WeaponConfig.Order = { "Shell", "HeavyShell", "Digger" }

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
} :: { [string]: Weapon }

return WeaponConfig
