--!strict
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local FxArena = require("./FxArena")
local FxDraw = require("./FxDraw")
local FxFlame = require("./FxFlame")
local FxWeaponKits = require("./FxWeaponKits")

local FxWeapons = {}

local log = Log.new("FxWeapons")

function FxWeapons.Reset(folder: Folder?)
	FxDraw.Reset(folder)
	FxFlame.Reset(folder)
end

-- Whether the weapon's kit draws this blast alone, without the ordinary fireball, authored impact and scorch.
function FxWeapons.Quiet(data: { [string]: any }): boolean
	local kit = FxWeaponKits.For(data.weaponId)
	if not kit or not kit.Quiet then
		return false
	end
	local ok, quiet = pcall(kit.Quiet, data)
	return ok and quiet == true
end

-- Extra drawing for a weapon's blast, from the weapon's own kit.
function FxWeapons.Blast(data: { [string]: any }, style: FxArena.Style)
	local kit = FxWeaponKits.For(data.weaponId)
	if kit and kit.Blast then
		local ok, err = pcall(kit.Blast, data, style)
		if not ok then
			log:Error(
				"weapon kit Blast failed for %s: %s; the blast draws without its extras",
				tostring(data.weaponId),
				tostring(err)
			)
		end
	end
end

-- Nothing waits at launch; kept because ProjectileFxController still calls it.
function FxWeapons.Launch(_weaponId: any, _samples: { { number } }, _style: FxArena.Style) end

return FxWeapons
