--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)

local ArenaArsenal = {
	level = 1,
	version = 0,
	unlocked = {} :: { [string]: boolean },
}

local rarityRank: { [string]: number } = {}
for index, info in WeaponConfig.Rarities do
	rarityRank[info.id] = index
end

local ordered: { string } = table.clone(WeaponConfig.Order)
table.sort(ordered, function(a: string, b: string): boolean
	local weaponA, weaponB = WeaponConfig.Weapons[a], WeaponConfig.Weapons[b]
	local rankA, rankB = rarityRank[weaponA.rarity] or 0, rarityRank[weaponB.rarity] or 0
	if rankA ~= rankB then
		return rankA < rankB
	end
	if weaponA.unlockLevel ~= weaponB.unlockLevel then
		return weaponA.unlockLevel < weaponB.unlockLevel
	end
	return a < b
end)

function ArenaArsenal.Ordered(): { string }
	return ordered
end

function ArenaArsenal.RarityColor(id: string): Color3
	local weapon = WeaponConfig.Weapons[id]
	local rank = if weapon then rarityRank[weapon.rarity] else nil
	return if rank then WeaponConfig.Rarities[rank].color else WeaponConfig.Rarities[1].color
end

function ArenaArsenal.Apply(data: any)
	if type(data) ~= "table" or type(data.unlocked) ~= "table" then
		return
	end
	table.clear(ArenaArsenal.unlocked)
	for _, id in data.unlocked do
		if type(id) == "string" and WeaponConfig.Weapons[id] then
			ArenaArsenal.unlocked[id] = true
		end
	end
	if type(data.level) == "number" then
		ArenaArsenal.level = data.level
	end
	ArenaArsenal.version += 1
end

-- In a match the server's ammo table is the truth: it lists every limited weapon this tank brought.
function ArenaArsenal.IsAvailable(id: string, ammo: { [string]: number }): boolean
	local weapon = WeaponConfig.Weapons[id]
	if not weapon then
		return false
	end
	if weapon.ammo ~= nil then
		return ammo[id] ~= nil
	end
	return weapon.unlockLevel <= 0 or ArenaArsenal.unlocked[id] == true
end

function ArenaArsenal.HasAmmo(id: string, ammo: { [string]: number }): boolean
	local weapon = WeaponConfig.Weapons[id]
	if not weapon or not ArenaArsenal.IsAvailable(id, ammo) then
		return false
	end
	return weapon.ammo == nil or (ammo[id] or 0) > 0
end

-- The next weapon in picker order that still has ammo, or nil when there is none.
function ArenaArsenal.Cycle(current: string, step: number, ammo: { [string]: number }): string?
	local index = table.find(ordered, current) or 1
	for offset = 1, #ordered do
		local id = ordered[(index - 1 + step * offset) % #ordered + 1]
		if ArenaArsenal.HasAmmo(id, ammo) then
			return id
		end
	end
	return nil
end

return ArenaArsenal
