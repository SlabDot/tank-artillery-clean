--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)

return {
	Name = "Folding Ladder",
	Icon = ImagesConfig.Craft("Wood"),
	Description = "Reaches the attic hatch and the high windows.",
	Required = {
		Plank = 4,
		Scrap = 2,
		Tape = 2,
	},
	Level = 2,
	CraftSeconds = 8,
	Use = Enums.ItemUse.Reach,
	Target = Enums.ItemTarget.Prop,
	Charges = 1,
	Cooldown = 0,
}
