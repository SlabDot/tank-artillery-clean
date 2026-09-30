--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Noise Maker",
	Icon = "",
	Description = "Thrown. Pulls Joe to wherever it lands, not to you.",
	Required = {
		Scrap = 2,
		Battery = 1,
		Wire = 1,
	},
	Level = 2,
	CraftSeconds = 5,
	Use = Enums.ItemUse.Distract,
	Target = Enums.ItemTarget.None,
	Charges = 2,
	Cooldown = 45,
}
