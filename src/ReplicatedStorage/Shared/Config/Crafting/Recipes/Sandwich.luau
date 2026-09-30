--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Sandwich",
	Icon = "",
	Description = "Two slices of found bread, pressed together. A whole meal.",
	Required = {},
	RequiredItems = {
		Bread = 2,
	},
	Level = 1,
	CraftSeconds = 5,
	Use = Enums.ItemUse.Eat,
	Target = Enums.ItemTarget.Self,
	Nutrition = 65,
	Charges = 1,
	Cooldown = 1,
}
