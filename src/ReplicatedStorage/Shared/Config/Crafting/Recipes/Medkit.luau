--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Field Medkit",
	Icon = "",
	Description = "Gets a downed teammate back on their feet faster.",
	Required = {
		Tape = 3,
		Solvent = 1,
		Glass = 1,
	},
	Level = 2,
	CraftSeconds = 7,
	Use = Enums.ItemUse.Heal,
	Target = Enums.ItemTarget.Player,
	Charges = 1,
	Cooldown = 0,
}
