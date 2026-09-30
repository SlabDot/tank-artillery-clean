--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Wire Cutters",
	Icon = "",
	Description = "Disarms alarm wiring and the traps Joe leaves out.",
	Required = {
		Scrap = 2,
		Spring = 2,
		Gear = 1,
	},
	Level = 3,
	CraftSeconds = 7,
	Use = Enums.ItemUse.DisableTrap,
	Target = Enums.ItemTarget.Prop,
	Charges = 4,
	Cooldown = 1,
}
