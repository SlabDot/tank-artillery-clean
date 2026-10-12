--!strict
local FxKitTypes = require(script.Parent:WaitForChild("FxKitTypes"))

export type ShellInfo = FxKitTypes.ShellInfo
export type Look = FxKitTypes.Look
export type Rider = FxKitTypes.Rider
export type BlastData = FxKitTypes.BlastData
export type Kit = FxKitTypes.Kit

local FxWeaponKits = {}

local kits: { [string]: Kit } = {}
for _, module in script.Parent:WaitForChild("Weapons"):GetChildren() do
	if module:IsA("ModuleScript") then
		kits[module.Name] = require(module) :: any
	end
end

-- The weapon's own module in Fx/Weapons, named after its id; nil when it only uses the defaults.
function FxWeaponKits.For(weaponId: any): Kit?
	return if type(weaponId) == "string" then kits[weaponId] else nil
end

return FxWeaponKits
