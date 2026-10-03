--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PlayerProfile = require(ServerScriptService.Modules.PlayerProfile)
local Arsenal = require(ServerScriptService.Modules.Weapons.Arsenal)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.WeaponUpgradeConfig)

local WeaponLevels = Packet("WeaponLevels")
local UpgradeWeapon = Packet("UpgradeWeapon")
local UpgradeResult = Packet("UpgradeResult")

local UPGRADE_GAP = 0.5
local MAX_ID_LENGTH = 64
-- There is no request packet, so the join-time push is repeated in case it lands before the client listens.
local RESEND_DELAYS = { 3, 10 }

local WeaponUpgradeService = {}

local lastUpgradeAt: { [Player]: number } = {}

local function clampLevel(value: any): number
	if type(value) ~= "number" or value ~= value then
		return 1
	end
	return math.clamp(math.floor(value), 1, WeaponUpgradeConfig.MaxLevel)
end

function WeaponUpgradeService:Levels(player: Player): { [string]: number }
	local saved = Loader.DataManager:GetValue(player, "WeaponLevels")
	local levels = {}
	if type(saved) == "table" then
		for id, level in saved do
			if type(id) == "string" and WeaponConfig.Weapons[id] then
				levels[id] = clampLevel(level)
			end
		end
	end
	return levels
end

function WeaponUpgradeService:Level(player: Player, weaponId: string): number
	return clampLevel(Loader.DataManager:GetValue(player, `WeaponLevels.{weaponId}`))
end

function WeaponUpgradeService:SendLevels(player: Player)
	if not PlayerProfile.IsLoaded(player) then
		return
	end
	WeaponLevels:FireClient(player, { levels = self:Levels(player) })
end

local function refund(player: Player, cost: number)
	if cost <= 0 then
		return
	end
	-- Not AddMedals: that also bumps TotalMedals, and a refund is not earned income.
	local DataManager = Loader.DataManager
	DataManager:SetValue(player, "Medals", Loader.InventoryService:Medals(player) + cost)
end

local function writeLevel(player: Player, weaponId: string, level: number): boolean
	local DataManager = Loader.DataManager
	if type(DataManager:GetValue(player, "WeaponLevels")) ~= "table" then
		if DataManager:SetValue(player, "WeaponLevels", {}) == nil then
			return false
		end
	end
	return DataManager:SetValue(player, `WeaponLevels.{weaponId}`, level) ~= nil
end

function WeaponUpgradeService:_upgrade(player: Player, weaponId: string): (number?, string?)
	if not PlayerProfile.IsLoaded(player) then
		return nil, "Your data is still loading"
	end
	local weapon = WeaponConfig.Weapons[weaponId]
	if not Arsenal.IsUnlocked(weapon, (Arsenal.Level(player))) then
		return nil, `Unlocks at level {weapon.unlockLevel}`
	end
	local current: number = self:Level(player, weaponId)
	local step = WeaponUpgradeConfig.Levels[current + 1]
	if current >= WeaponUpgradeConfig.MaxLevel or not step then
		return nil, "Already at max level"
	end
	local cost = math.max(0, math.floor(step.cost))
	if cost > 0 and not Loader.InventoryService:TakeMedals(player, cost) then
		return nil, "Not enough medals"
	end
	if not writeLevel(player, weaponId, current + 1) then
		refund(player, cost)
		return nil, "Upgrade failed, medals refunded"
	end
	return current + 1, nil
end

function WeaponUpgradeService:_onUpgrade(player: Player, payload: any)
	if type(payload) ~= "table" then
		return
	end
	local weaponId = payload.weaponId
	if type(weaponId) ~= "string" or #weaponId > MAX_ID_LENGTH or not WeaponConfig.Weapons[weaponId] then
		UpgradeResult:FireClient(player, { ok = false, reason = "Unknown weapon" })
		return
	end
	local now = os.clock()
	local last = lastUpgradeAt[player]
	if last and now - last < UPGRADE_GAP then
		return
	end
	lastUpgradeAt[player] = now

	local level, reason = self:_upgrade(player, weaponId)
	if level then
		Loader.InventoryService:SendInventory(player)
	end
	self:SendLevels(player)
	UpgradeResult:FireClient(player, { ok = level ~= nil, weaponId = weaponId, level = level, reason = reason })
end

function WeaponUpgradeService:Init() end

function WeaponUpgradeService:Start()
	UpgradeWeapon.OnServerEvent:Connect(function(player: Player, payload: any)
		self:_onUpgrade(player, payload)
	end)
	PlayerProfile.OnLoaded(function(player: Player)
		self:SendLevels(player)
		for _, delay in RESEND_DELAYS do
			task.delay(delay, function()
				if player.Parent then
					self:SendLevels(player)
				end
			end)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastUpgradeAt[player] = nil
	end)
end

return WeaponUpgradeService
