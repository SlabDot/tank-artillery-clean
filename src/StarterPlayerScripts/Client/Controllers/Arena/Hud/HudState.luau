--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local HudTypes = require(script.Parent:WaitForChild("HudTypes"))

local HudState = {
	handlers = nil :: HudTypes.Handlers?,
	root = nil :: GuiObject?,
	matchRoot = nil :: GuiObject?,
	dockRoot = nil :: GuiObject?,
	bottomCover = nil :: GuiObject?,
	cache = {} :: { [string]: any },
	controls = {} :: { GuiButton },
	controlsEnabled = false,
	dimmables = {} :: { TextLabel },
	holding = {} :: { [GuiButton]: string },
	lastAmmo = {} :: { [string]: number },
	selectedWeapon = WeaponConfig.Default :: string,
	shownWeapon = "",
	activeUserId = nil :: number?,
}

function HudState.Changed(key: string, value: any): boolean
	if HudState.cache[key] == value then
		return false
	end
	HudState.cache[key] = value
	return true
end

function HudState.Reset()
	table.clear(HudState.cache)
	table.clear(HudState.holding)
	table.clear(HudState.lastAmmo)
	HudState.shownWeapon = ""
	HudState.activeUserId = nil
end

return HudState
