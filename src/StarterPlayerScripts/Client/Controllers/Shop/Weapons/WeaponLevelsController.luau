--!strict

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Signal = require("@game/ReplicatedStorage/Packages/Signal")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")

local WeaponLevels = Packet("WeaponLevels")

local WeaponLevelsController = {}
WeaponLevelsController.Changed = Signal.new()

local levels: { [string]: number } = {}
local xp: { [string]: number } = {}
local received = false

-- A weapon has the XP for its next level.
local function ready(id: string): boolean
	local needed = WeaponLevel.XpForNext(levels[id] or 1)
	return needed ~= nil and (xp[id] or 0) >= needed
end

function WeaponLevelsController:GetLevel(weaponId: string): number
	return levels[weaponId] or 1
end

function WeaponLevelsController:GetXp(weaponId: string): number
	return xp[weaponId] or 0
end

function WeaponLevelsController:GetAll(): { [string]: number }
	return table.clone(levels)
end

-- Weapons whose XP has filled to their next upgrade (the count on the WEAPONS badge).
function WeaponLevelsController:ReadyCount(): number
	local count = 0
	for id in xp do
		if ready(id) then
			count += 1
		end
	end
	return count
end

-- Whether weapon `id` has filled to its next upgrade.
function WeaponLevelsController:IsReady(id: string): boolean
	return ready(id)
end

function WeaponLevelsController:AnyReady(): boolean
	for id in xp do
		if ready(id) then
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
