--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Glass Shard",
	Icon = "",
	Description = "Sharp, and loud when dropped.",
	Rarity = Enums.Rarity.Uncommon,
	Kind = Enums.MaterialKind.Base,
	StackSize = 6,
	Model = "Glass",
	Noise = Enums.NoiseKind.Break,
}
