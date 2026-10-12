--!strict
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")

-- "Uses" counts shots fired with the weapon, "Damage" the damage it dealt to enemy tanks, "Kills" the tanks it destroyed.
export type Stat = "Uses" | "Damage" | "Kills"

export type Task = { stat: Stat, goal: number }

-- level: the weapon level the star needs before it can be claimed (its tasks count before that).
-- trail: the colours of the extra streak every shell of a weapon with this star leaves (looks only, no power).
export type Star = { level: number, tasks: { Task }, grants: { RewardsConfig.Grant }, trail: { Color3 } }

local MasteryConfig = {}

-- Every weapon earns the same three stars in order: a star is claimed once both its tasks are done. Counters are
-- lifetime, so a later star's tasks may already be done when the one before it is claimed.
MasteryConfig.Stars = {
	{
		level = 2,
		tasks = { { stat = "Uses", goal = 50 }, { stat = "Damage", goal = 5000 } },
		grants = { { kind = "Item", id = "WheelSpin", amount = 1 }, { kind = "Medals", amount = 25 } },
		trail = { Color3.fromRGB(255, 226, 120), Color3.fromRGB(255, 170, 40) },
	},
	{
		level = 3,
		tasks = { { stat = "Kills", goal = 15 }, { stat = "Damage", goal = 25000 } },
		grants = { { kind = "Item", id = "WeaponCrate", amount = 1 }, { kind = "CoinBoost", amount = 900 } },
		trail = {
			Color3.fromRGB(255, 80, 80),
			Color3.fromRGB(255, 220, 60),
			Color3.fromRGB(80, 230, 120),
			Color3.fromRGB(70, 160, 255),
			Color3.fromRGB(190, 110, 255),
		},
	},
	{
		level = 4,
		tasks = { { stat = "Kills", goal = 50 }, { stat = "Damage", goal = 75000 } },
		grants = {
			{ kind = "Item", id = "PurplePack", amount = 1 },
			{ kind = "Keys", amount = 1 },
			{ kind = "Item", id = "PickCard", amount = 1 },
		},
		trail = { Color3.fromRGB(255, 240, 160), Color3.fromRGB(255, 120, 30), Color3.fromRGB(200, 30, 60) },
	},
} :: { Star }

MasteryConfig.StatText = {
	Uses = "%s shots",
	Damage = "%s damage",
	Kills = "%s kills",
} :: { [Stat]: string }

return MasteryConfig
