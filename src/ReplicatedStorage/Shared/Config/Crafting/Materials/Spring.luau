--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Spring",
	Icon = "",
	Description = "Tension in a small package.",
	Rarity = Enums.Rarity.Uncommon,
	Kind = Enums.MaterialKind.Base,
	StackSize = 6,
	Model = "Spring",
	Noise = Enums.NoiseKind.Drop,
}
