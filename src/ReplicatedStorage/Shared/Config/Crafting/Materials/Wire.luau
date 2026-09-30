--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Copper Wire",
	Icon = "",
	Description = "Stripped from the walls. Carries a current, badly.",
	Rarity = Enums.Rarity.Common,
	Kind = Enums.MaterialKind.Base,
	StackSize = 10,
	Model = "Wire",
	Noise = Enums.NoiseKind.Drop,
}
