--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Signal = require(ReplicatedStorage.Packages.Signal)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponUpgradeConfig)
local WeaponLevel = require(ReplicatedStorage.Shared.Util.Data.WeaponLevel)

local WeaponLevels = Packet("WeaponLevels")

local WeaponLevelsController = {}
WeaponLevelsController.Changed = Signal.new()

local levels: { [string]: number } = {}
local xp: { [string]: number } = {}
local received = false

function WeaponLevelsController:GetLevel(weaponId: string): number
	return levels[weaponId] or 1
end

function WeaponLevelsController:GetXp(weaponId: string): number
	return xp[weaponId] or 0
end

function WeaponLevelsController:GetAll(): { [string]: number }
	return table.clone(levels)
end

-- Some weapon's XP is full, so it can be upgraded now (weapon XP only builds on weapons the player has).
-- Weapons whose XP has filled to their next upgrade (the count on the WEAPONS badge).
function WeaponLevelsController:ReadyCount(): number
	local count = 0
	for id, earned in xp do
		local needed = WeaponLevel.XpForNext(levels[id] or 1)
		if needed and earned >= needed then
			count += 1
		end
	end
	return count
end

-- Whether weapon `id` has filled to its next upgrade.
function WeaponLevelsController:IsReady(id: string): boolean
	local needed = WeaponLevel.XpForNext(levels[id] or 1)
	return needed ~= nil and (xp[id] or 0) >= needed
end

function WeaponLevelsController:AnyReady(): boolean
	for id, earned in xp do
		local needed = WeaponLevel.XpForNext(levels[id] or 1)
		if needed and earned >= needed then
			return true
		end
	end
	return false
end

function WeaponLevelsController:HasData(): boolean
	return received
end

local function apply(data: any)
	if type(data) ~= "table" or type(data.levels) ~= "table" then
		return
	end
	table.clear(levels)
	for id, level in data.levels do
		if type(id) == "string" and WeaponConfig.Weapons[id] and type(level) == "number" and level == level then
			levels[id] = math.clamp(math.floor(level), 1, WeaponUpgradeConfig.MaxLevel)
		end
	end
	table.clear(xp)
	if type(data.xp) == "table" then
		for id, value in data.xp do
			if type(id) == "string" and WeaponConfig.Weapons[id] and type(value) == "number" and value == value then
				xp[id] = math.max(0, math.floor(value))
			end
		end
	end
	received = true
	WeaponLevelsController.Changed:Fire()
end

function WeaponLevelsController:Init() end

function WeaponLevelsController:Start()
	WeaponLevels.OnClientEvent:Connect(apply)
end

return WeaponLevelsController
