--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Fuse Coupler",
	Icon = "",
	Description = "The fuse box takes this and nothing else.",
	Required = {
		Fuse = 1,
		Gear = 1,
		Wire = 2,
	},
	Level = 4,
	CraftSeconds = 12,
	Use = Enums.ItemUse.Objective,
	Target = Enums.ItemTarget.Prop,
	Charges = 1,
	Cooldown = 0,
	RevealedBy = { "Cutters" },
}
