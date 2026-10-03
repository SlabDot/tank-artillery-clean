--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Signal = require(ReplicatedStorage.Packages.Signal)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.WeaponUpgradeConfig)

local WeaponLevels = Packet("WeaponLevels")

local WeaponLevelsController = {}
WeaponLevelsController.Changed = Signal.new()

local levels: { [string]: number } = {}
local received = false

function WeaponLevelsController:GetLevel(weaponId: string): number
	return levels[weaponId] or 1
end

function WeaponLevelsController:GetAll(): { [string]: number }
	return table.clone(levels)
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
	received = true
	WeaponLevelsController.Changed:Fire()
end

function WeaponLevelsController:Init() end

function WeaponLevelsController:Start()
	WeaponLevels.OnClientEvent:Connect(apply)
end

return WeaponLevelsController
