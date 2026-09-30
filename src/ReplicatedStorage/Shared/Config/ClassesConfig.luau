--!strict

export type UnlockKind = "Free" | "Currency" | "Stat" | "Gamepass"

export type Unlock = {
	kind: UnlockKind,
	price: number?,
	stat: string?,
	atLeast: number?,
	gamepass: string?,
	text: string,
}

-- Every perk is a multiplier on a base value, or a flat addition where the field name says so.
-- A missing field means "no change"; callers read a perk through ClassService:Perk.
export type Perks = {
	HealthMul: number?,
	MoveSpeedMul: number?,
	FuelMul: number?,
	DamageMul: number?,
	BlastRadiusMul: number?,
	AmmoAdd: number?,
}

export type Class = {
	id: string,
	name: string,
	blurb: string,
	unlock: Unlock,
	base: Perks,
	-- Each level past 1 adds this to the matching base perk, up to MaxLevel.
	perLevel: Perks,
}

local ClassesConfig = {}

-- XP to go from `level` to `level + 1` is XpBase * XpGrowth^(level - 1). ClassService builds the
-- ProgressionKit.Tracks curve from these, so the numbers stay data.
ClassesConfig.MaxLevel = 10
ClassesConfig.XpBase = 120
ClassesConfig.XpGrowth = 1.45

ClassesConfig.Classes = {
	{
		id = "Standard",
		name = "Standard",
		blurb = "Balanced in every way. The default tank.",
		unlock = { kind = "Free", text = "Unlocked by default" },
		base = { HealthMul = 1 },
		perLevel = { HealthMul = 0.01 },
	},
	{
		id = "Heavy",
		name = "Heavy",
		blurb = "Tough and slow. Soaks hits, crawls across the map.",
		unlock = { kind = "Currency", price = 1200, text = "1,200 Currency" },
		base = { HealthMul = 1.4, MoveSpeedMul = 0.7, FuelMul = 0.8 },
		perLevel = { HealthMul = 0.02 },
	},
	{
		id = "Scout",
		name = "Scout",
		blurb = "Fragile but quick, with fuel to reposition every turn.",
		unlock = { kind = "Currency", price = 2000, text = "2,000 Currency" },
		base = { HealthMul = 0.8, MoveSpeedMul = 1.3, FuelMul = 1.6 },
		perLevel = { FuelMul = 0.03 },
	},
	{
		id = "Sapper",
		name = "Sapper",
		blurb = "Bigger craters and an extra shot of most weapons. Reshapes the battlefield.",
		unlock = { kind = "Currency", price = 2800, text = "2,800 Currency" },
		base = { BlastRadiusMul = 1.2, AmmoAdd = 1 },
		perLevel = { BlastRadiusMul = 0.01 },
	},
	{
		id = "Marksman",
		name = "Marksman",
		blurb = "Shells hit harder, but the tank is brittle and slow to move.",
		unlock = { kind = "Stat", stat = "Wins", atLeast = 10, text = "Win 10 matches" },
		base = { DamageMul = 1.2, HealthMul = 0.9, FuelMul = 0.8 },
		perLevel = { DamageMul = 0.01 },
	},
} :: { Class }

return ClassesConfig
