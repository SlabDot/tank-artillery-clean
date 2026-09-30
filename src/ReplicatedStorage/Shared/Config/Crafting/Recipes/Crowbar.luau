--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Crowbar",
	Icon = "",
	Description = "Forces a stuck door. Three good pulls before it bends.",
	Required = {
		Scrap = 3,
		Tape = 1,
	},
	Level = 2,
	CraftSeconds = 4,
	Use = Enums.ItemUse.UnlockDoor,
	Target = Enums.ItemTarget.Door,
	Charges = 3,
	Cooldown = 2,
}
