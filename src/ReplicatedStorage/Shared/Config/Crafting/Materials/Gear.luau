--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Machined Gear",
	Icon = "",
	Description = "Precision cut. Came out of something that mattered.",
	Rarity = Enums.Rarity.Rare,
	Kind = Enums.MaterialKind.Base,
	StackSize = 3,
	Model = "Gear",
	Noise = Enums.NoiseKind.Drop,
}
