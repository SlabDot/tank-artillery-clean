--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Signal = require(ReplicatedStorage.Packages.Signal)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponUpgradeConfig)
local WeaponLevel = require(ReplicatedStorage.Shared.Util.Data.WeaponLevel)
local Wallet = require(ReplicatedStorage.Shared.Util.Data.Wallet)

local WeaponLevels = Packet("WeaponLevels")

local WeaponLevelsController = {}
WeaponLevelsController.Changed = Signal.new()

local levels: { [string]: number } = {}
local xp: { [string]: number } = {}
local stars: { [string]: number } = {}
local received = false

-- Total XP a max-level weapon needs for its next star, or nil when it isn't max level or has every star.
local function starGoal(id: string): number?
	if (levels[id] or 1) < WeaponUpgradeConfig.MaxLevel then
		return nil
	end
	local star = WeaponUpgradeConfig.Stars[(stars[id] or 0) + 1]
	return if star then star.xp else nil
end

-- A weapon can level up, or ascend to its next star with the Medals for it.
local function ready(id: string): boolean
	local needed = WeaponLevel.XpForNext(levels[id] or 1)
	if needed then
		return (xp[id] or 0) >= needed
	end
	local goal = starGoal(id)
	local star = WeaponUpgradeConfig.Stars[(stars[id] or 0) + 1]
	return goal ~= nil and star ~= nil and (xp[id] or 0) >= goal and Wallet.Get() >= star.medals
end

function WeaponLevelsController:GetLevel(weaponId: string): number
	return levels[weaponId] or 1
end

function WeaponLevelsController:GetXp(weaponId: string): number
	return xp[weaponId] or 0
end

function WeaponLevelsController:GetStars(weaponId: string): number
	return stars[weaponId] or 0
end

function WeaponLevelsController:StarGoal(weaponId: string): number?
	return starGoal(weaponId)
end

function WeaponLevelsController:GetAll(): { [string]: number }
	return table.clone(levels)
end

-- Some weapon's XP is full, so it can be upgraded now (weapon XP only builds on weapons the player has).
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

-- Whether weapon `id` has filled to its next upgrade or star.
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
	table.clear(stars)
	if type(data.stars) == "table" then
		for id, value in data.stars do
			if type(id) == "string" and WeaponConfig.Weapons[id] and type(value) == "number" and value == value then
				stars[id] = math.clamp(math.floor(value), 0, #WeaponUpgradeConfig.Stars)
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
