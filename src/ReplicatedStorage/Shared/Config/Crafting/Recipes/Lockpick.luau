--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

return {
	Name = "Lockpick",
	Icon = "",
	Description = "Opens one lock quietly, then snaps.",
	Required = {
		Wire = 2,
		Spring = 1,
	},
	Level = 1,
	CraftSeconds = 5,
	Use = Enums.ItemUse.UnlockDoor,
	Target = Enums.ItemTarget.Door,
	Charges = 1,
	Cooldown = 0,
}
