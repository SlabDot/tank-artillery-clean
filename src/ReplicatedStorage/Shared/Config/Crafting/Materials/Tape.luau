--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Duct Tape",
	Icon = "",
	Description = "Holds anything together for exactly as long as it needs to.",
	Rarity = Enums.Rarity.Common,
	Kind = Enums.MaterialKind.Base,
	StackSize = 8,
	Model = "Tape",
	Noise = Enums.NoiseKind.Drop,
}
