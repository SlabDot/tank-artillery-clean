--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Fruit Jar",
	Icon = "",
	Description = "Apples packed into a jar. Keeps a whole team fed between objectives.",
	Required = {
		Glass = 1,
	},
	RequiredItems = {
		Apple = 2,
	},
	Level = 2,
	CraftSeconds = 6,
	Use = Enums.ItemUse.Eat,
	Target = Enums.ItemTarget.Self,
	Nutrition = 40,
	Charges = 2,
	Cooldown = 1,
}
