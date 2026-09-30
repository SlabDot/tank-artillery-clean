--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Master Key",
	Icon = "",
	Description = "Cut from the blank. Opens every lock in the house.",
	Required = {
		KeyBlank = 1,
		Gear = 2,
		Fuse = 1,
	},
	Level = 4,
	CraftSeconds = 15,
	Use = Enums.ItemUse.UnlockDoor,
	Target = Enums.ItemTarget.Door,
	Charges = 99,
	Cooldown = 0,
	RevealedBy = { "FuseCoupler" },
}
