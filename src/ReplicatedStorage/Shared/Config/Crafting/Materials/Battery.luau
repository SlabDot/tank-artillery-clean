--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Battery",
	Icon = "",
	Description = "Half charged, probably. Powers anything that needs to make noise.",
	Rarity = Enums.Rarity.Uncommon,
	Kind = Enums.MaterialKind.Base,
	StackSize = 4,
	Model = "Battery",
	Noise = Enums.NoiseKind.Drop,
}
