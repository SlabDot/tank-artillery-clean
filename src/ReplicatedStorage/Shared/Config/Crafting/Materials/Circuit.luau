--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Circuit Board",
	Icon = "",
	Description = "Still intact. The only way to build anything clever.",
	Rarity = Enums.Rarity.Rare,
	Kind = Enums.MaterialKind.Base,
	StackSize = 3,
	Model = "Circuit",
	Noise = Enums.NoiseKind.Drop,
}
