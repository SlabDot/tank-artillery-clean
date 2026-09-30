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
-- A missing field means "no change"; ClassService applies only what is present.
export type Perks = {
	WalkSpeedMul: number?,
	SprintSpeedMul: number?,
	StaminaMaxMul: number?,
	StaminaRegenMul: number?,
	NoiseMul: number?,
	CraftSpeedMul: number?,
	CarryCapacityAdd: number?,
	MaterialYieldAdd: number?,
	ReviveSpeedMul: number?,
	InteractSpeedMul: number?,
	HidingLeakMul: number?,
	JoeSightRangeMul: number?,
	DownsBeforeCaughtAdd: number?,
	MaterialPingRadius: number?,
	StunDurationMul: number?,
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
-- ProgressionKit.Tracks curve from these, so the numbers stay data. 120 rising 45% per level puts
-- level 10 at roughly 4,600 total XP, about 25 full rounds.
ClassesConfig.MaxLevel = 10
ClassesConfig.XpBase = 120
ClassesConfig.XpGrowth = 1.45
-- Health left after a catch granted by DownsBeforeCaughtAdd on a difficulty with no survivable
-- catches of its own (Hard), where there is no last tier value to reuse.
ClassesConfig.ExtraCatchHealthFraction = 0.25

ClassesConfig.Classes = {
	{
		id = "Scavenger",
		name = "Scavenger",
		blurb = "Carries more and finds more. The default way into the house.",
		unlock = { kind = "Free", text = "Unlocked by default" },
		base = { CarryCapacityAdd = 6, MaterialYieldAdd = 0, MaterialPingRadius = 25 },
		perLevel = { CarryCapacityAdd = 2, MaterialPingRadius = 3 },
	},
	{
		id = "Runner",
		name = "Runner",
		blurb = "Outpaces Joe in a straight line and recovers faster between sprints.",
		unlock = { kind = "Currency", price = 1200, text = "1,200 Currency" },
		base = { SprintSpeedMul = 1.10, StaminaMaxMul = 1.20, StaminaRegenMul = 1.25 },
		perLevel = { SprintSpeedMul = 0.008, StaminaRegenMul = 0.03 },
	},
	{
		id = "Ghost",
		name = "Ghost",
		blurb = "Moves quietly and leaks almost nothing from a hiding spot.",
		unlock = { kind = "Currency", price = 2000, text = "2,000 Currency" },
		base = { NoiseMul = 0.65, HidingLeakMul = 0.5, JoeSightRangeMul = 0.9 },
		perLevel = { NoiseMul = -0.015, HidingLeakMul = -0.03 },
	},
	{
		id = "Tinkerer",
		name = "Tinkerer",
		blurb = "Crafts fast and holds an extra item. Sabotage lands harder.",
		unlock = { kind = "Currency", price = 2800, text = "2,800 Currency" },
		base = { CraftSpeedMul = 1.35, InteractSpeedMul = 1.15, StunDurationMul = 1.25 },
		perLevel = { CraftSpeedMul = 0.03, StunDurationMul = 0.02 },
	},
	{
		id = "Medic",
		name = "Medic",
		blurb = "Picks teammates up quickly and survives one more grab than anyone else.",
		unlock = { kind = "Stat", stat = "Escapes", atLeast = 10, text = "Escape 10 times" },
		base = { ReviveSpeedMul = 1.6, DownsBeforeCaughtAdd = 1 },
		perLevel = { ReviveSpeedMul = 0.05 },
	},
	{
		id = "Scout",
		name = "Scout",
		blurb = "Reads the house: longer material pings and a wider sense of where Joe is.",
		unlock = { kind = "Stat", stat = "SecretsFound", atLeast = 15, text = "Find 15 secrets" },
		base = { MaterialPingRadius = 55, WalkSpeedMul = 1.05, JoeSightRangeMul = 0.95 },
		perLevel = { MaterialPingRadius = 5 },
	},
} :: { Class }

return ClassesConfig
