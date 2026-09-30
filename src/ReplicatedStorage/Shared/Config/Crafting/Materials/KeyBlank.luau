--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Key Blank",
	Icon = "",
	Description = "Uncut brass. There is exactly one in the house.",
	Rarity = Enums.Rarity.Secret,
	Kind = Enums.MaterialKind.Special,
	StackSize = 1,
	Model = "KeyBlank",
	Noise = Enums.NoiseKind.Drop,
}
