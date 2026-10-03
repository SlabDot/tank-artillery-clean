--!strict
export type Level = { cost: number, damageMul: number, blastMul: number }

local WeaponUpgradeConfig = {}

WeaponUpgradeConfig.MaxLevel = 4

-- Index = weapon level. Level 1 is what every weapon starts at; cost is the medals to reach that level.
WeaponUpgradeConfig.Levels = {
	{ cost = 0, damageMul = 1, blastMul = 1 },
	{ cost = 100, damageMul = 1.08, blastMul = 1.05 },
	{ cost = 250, damageMul = 1.16, blastMul = 1.1 },
	{ cost = 500, damageMul = 1.25, blastMul = 1.15 },
} :: { Level }

return WeaponUpgradeConfig
