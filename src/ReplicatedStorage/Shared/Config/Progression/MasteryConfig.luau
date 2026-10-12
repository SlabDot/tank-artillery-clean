--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RewardsConfig = require(ReplicatedStorage.Shared.Config.Progression.RewardsConfig)

-- "Uses" counts shots fired with the weapon, "Damage" the damage it dealt to enemy tanks, "Kills" the tanks it destroyed.
export type Stat = "Uses" | "Damage" | "Kills"

export type Tier = { stat: Stat, goal: number, grants: { RewardsConfig.Grant } }

local MasteryConfig = {}

-- Every weapon has the same chain, claimed in order. Counters are lifetime, so a later tier may already be done
-- when the one before it is claimed.
MasteryConfig.Tiers = {
	{ stat = "Uses", goal = 10, grants = { { kind = "Medals", amount = 25 } } },
	{ stat = "Damage", goal = 1000, grants = { { kind = "Item", id = "WheelSpin", amount = 1 } } },
	{ stat = "Kills", goal = 3, grants = { { kind = "Item", id = "WeaponCrate", amount = 1 } } },
	{ stat = "Uses", goal = 100, grants = { { kind = "CoinBoost", amount = 900 } } },
	{
		stat = "Damage",
		goal = 10000,
		grants = { { kind = "Item", id = "PickCard", amount = 1 }, { kind = "Medals", amount = 100 } },
	},
	{
		stat = "Kills",
		goal = 25,
		grants = { { kind = "Item", id = "PurplePack", amount = 1 }, { kind = "Keys", amount = 1 } },
	},
} :: { Tier }

MasteryConfig.StatText = {
	Uses = "Fire it %s times",
	Damage = "Deal %s damage with it",
	Kills = "Destroy %s tanks with it",
} :: { [Stat]: string }

return MasteryConfig
