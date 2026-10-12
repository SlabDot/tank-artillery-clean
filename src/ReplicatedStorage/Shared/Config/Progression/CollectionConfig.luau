--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RewardsConfig = require(ReplicatedStorage.Shared.Config.Progression.RewardsConfig)

local CollectionConfig = {}

-- Collection points for everything a player has: each weapon, each weapon level past 1, each star, each mastery tier
-- claimed, each skin and each explosion.
CollectionConfig.Points = {
	Weapon = 1,
	WeaponLevel = 1,
	WeaponStar = 2,
	MasteryTier = 1,
	Skin = 2,
	Explosion = 2,
}

CollectionConfig.PointsPerLevel = 15

-- Collection level n pays Rewards[n], or the Repeat cycle past the list (indexed by level). Claimed in order.
CollectionConfig.Rewards = {
	[2] = { { kind = "Medals", amount = 50 } },
	[3] = { { kind = "Item", id = "WheelSpin", amount = 1 } },
	[4] = { { kind = "Item", id = "WeaponCrate", amount = 1 } },
	[5] = { { kind = "CoinBoost", amount = 900 } },
	[6] = { { kind = "Item", id = "PickCard", amount = 1 } },
	[7] = { { kind = "Medals", amount = 100 }, { kind = "Keys", amount = 1 } },
	[8] = { { kind = "Item", id = "CardboardCrate", amount = 2 } },
	[9] = { { kind = "Item", id = "PurplePack", amount = 1 } },
	[10] = { { kind = "Item", id = "SkinTicket", amount = 1 } },
} :: { [number]: { RewardsConfig.Grant } }

CollectionConfig.Repeat = {
	{ { kind = "Item", id = "WheelSpin", amount = 1 } },
	{ { kind = "Medals", amount = 150 } },
	{ { kind = "CoinBoost", amount = 1800 } },
	{ { kind = "Item", id = "WeaponCrate", amount = 2 }, { kind = "Item", id = "PickCard", amount = 1 } },
	{ { kind = "Item", id = "PurplePack", amount = 1 }, { kind = "Keys", amount = 2 } },
} :: { { RewardsConfig.Grant } }

function CollectionConfig.Level(points: number): number
	return math.floor(math.max(0, points) / CollectionConfig.PointsPerLevel) + 1
end

function CollectionConfig.PointsFor(level: number): number
	return (level - 1) * CollectionConfig.PointsPerLevel
end

function CollectionConfig.RewardFor(level: number): { RewardsConfig.Grant }
	local fixed = CollectionConfig.Rewards[level]
	if fixed then
		return fixed
	end
	local cycle = CollectionConfig.Repeat
	return cycle[(level - 1) % #cycle + 1]
end

return CollectionConfig
