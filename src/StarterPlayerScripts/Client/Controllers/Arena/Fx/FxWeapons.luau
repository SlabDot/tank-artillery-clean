--!strict
local FxArena = require(script.Parent:WaitForChild("FxArena"))
local FxDraw = require(script.Parent:WaitForChild("FxDraw"))
local FxFlame = require(script.Parent:WaitForChild("FxFlame"))
local FxWeaponKits = require(script.Parent:WaitForChild("FxWeaponKits"))

local FxWeapons = {}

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
			warn("[FxWeapons] weapon kit Blast failed:", err)
		end
	end
end

-- Nothing waits at launch any more; kept because ProjectileFxController still calls it.
function FxWeapons.Launch(_weaponId: any, _samples: { { number } }, _style: FxArena.Style) end

return FxWeapons
