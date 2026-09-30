--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Smoke Can",
	Icon = "",
	Description = "Breaks line of sight in a room. Buys seconds, not safety.",
	Required = {
		Solvent = 1,
		Tape = 2,
		Scrap = 1,
	},
	Level = 2,
	CraftSeconds = 6,
	Use = Enums.ItemUse.Distract,
	Target = Enums.ItemTarget.None,
	Charges = 1,
	Cooldown = 45,
}
