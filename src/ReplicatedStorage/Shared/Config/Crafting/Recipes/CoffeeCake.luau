--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Coffee Cake",
	Icon = "",
	Description = "A dense slice. Keeps you going.",
	Required = {},
	RequiredItems = {},
	Found = true,
	Level = 1,
	CraftSeconds = 0,
	Use = Enums.ItemUse.Eat,
	Target = Enums.ItemTarget.Self,
	Nutrition = 25,
	Charges = 1,
	Cooldown = 1,
}
