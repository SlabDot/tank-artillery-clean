--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local HudTypes = require(script.Parent.HudTypes)

local HudState = {
	handlers = nil :: HudTypes.Handlers?,
	keyboard = false,
	hoverEnabled = false,
	root = nil :: Frame?,
	dockRoot = nil :: Frame?,
	cache = {} :: { [string]: any },
	controls = {} :: { HudTypes.Btn },
	dimmables = {} :: { TextLabel },
	holding = {} :: { [TextButton]: string },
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
