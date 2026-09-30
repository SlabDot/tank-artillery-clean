--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Milk",
	Icon = "",
	Description = "Two swigs before it turns. Check the date, do not check the date.",
	Required = {},
	RequiredItems = {},
	Found = true,
	Level = 1,
	CraftSeconds = 0,
	Use = Enums.ItemUse.Eat,
	Target = Enums.ItemTarget.Self,
	Nutrition = 12,
	Charges = 2,
	Cooldown = 1,
}
