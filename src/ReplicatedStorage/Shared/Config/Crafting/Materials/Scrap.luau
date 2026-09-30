--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Scrap Metal",
	Icon = "",
	Description = "Bent sheet metal. The backbone of most improvised tools.",
	Rarity = Enums.Rarity.Common,
	Kind = Enums.MaterialKind.Base,
	StackSize = 12,
	Model = "Scrap",
	Noise = Enums.NoiseKind.Drop,
}
