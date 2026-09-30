--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Improvised Taser",
	Icon = "",
	Description = "Stops Joe where he stands. Once.",
	Required = {
		Battery = 2,
		Wire = 3,
		Circuit = 1,
	},
	Level = 3,
	CraftSeconds = 10,
	Use = Enums.ItemUse.Stun,
	Target = Enums.ItemTarget.Joe,
	Charges = 1,
	Cooldown = 30,
	RevealedBy = { "NoiseMaker" },
}
