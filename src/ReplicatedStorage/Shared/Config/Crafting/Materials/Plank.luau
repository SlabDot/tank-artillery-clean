--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)

return {
	Name = "Wood Plank",
	Icon = ImagesConfig.Craft("Wood"),
	Description = "Pried off a crate. Heavy, and it clatters.",
	Rarity = Enums.Rarity.Common,
	Kind = Enums.MaterialKind.Base,
	StackSize = 6,
	Model = "Plank",
	Noise = Enums.NoiseKind.Drop,
}
