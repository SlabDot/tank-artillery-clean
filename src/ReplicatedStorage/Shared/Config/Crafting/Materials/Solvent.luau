--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Solvent",
	Icon = "",
	Description = "Dissolves what it should not. Handle away from Joe.",
	Rarity = Enums.Rarity.Uncommon,
	Kind = Enums.MaterialKind.Base,
	StackSize = 3,
	Model = "Solvent",
	Noise = Enums.NoiseKind.Drop,
}
