--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local PlayerProfile = require(ServerScriptService.Modules.Core.PlayerProfile)
local Arsenal = require(ServerScriptService.Modules.Weapons.Arsenal)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponUpgradeConfig)
local WeaponLevel = require(ReplicatedStorage.Shared.Util.Data.WeaponLevel)

local WeaponLevels = Packet("WeaponLevels")
local UpgradeWeapon = Packet("UpgradeWeapon")
local UpgradeResult = Packet("UpgradeResult")

local UPGRADE_GAP = 0.5
local MAX_ID_LENGTH = 64
-- There is no request packet, so the join-time push is repeated in case it lands before the client listens.
local RESEND_DELAYS = { 3, 10 }

local WeaponUpgradeService = {}

local lastUpgradeAt: { [Player]: number } = {}
local xpChanged: { [Player]: boolean } = {}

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

function WeaponUpgradeService:Stars(player: Player): { [string]: number }
	local saved = Loader.DataManager:GetValue(player, "WeaponStars")
	local stars = {}
	if type(saved) == "table" then
		for id, value in saved do
			if type(id) == "string" and WeaponConfig.Weapons[id] and type(value) == "number" and value == value then
				stars[id] = math.clamp(math.floor(value), 0, #WeaponUpgradeConfig.Stars)
			end
		end
	end
	return stars
end

function WeaponUpgradeService:Xp(player: Player, weaponId: string): number
	local value = Loader.DataManager:GetValue(player, `WeaponXp.{weaponId}`)
	return if type(value) == "number" and value == value then math.max(0, value) else 0
end

function WeaponUpgradeService:AllXp(player: Player): { [string]: number }
	local saved = Loader.DataManager:GetValue(player, "WeaponXp")
	local xp = {}
	if type(saved) == "table" then
		for id, value in saved do
			if type(id) == "string" and WeaponConfig.Weapons[id] and type(value) == "number" and value == value then
				xp[id] = math.max(0, math.floor(value))
			end
		end
	end
	return xp
end

function WeaponUpgradeService:SendLevels(player: Player)
	if not PlayerProfile.IsLoaded(player) then
		return
	end
	xpChanged[player] = nil
	WeaponLevels:FireClient(player, { levels = self:Levels(player), xp = self:AllXp(player), stars = self:Stars(player) })
end

local function writeEntry(player: Player, root: string, weaponId: string, value: number): boolean
	local DataManager = Loader.DataManager
	if type(DataManager:GetValue(player, root)) ~= "table" then
		if DataManager:SetValue(player, root, {}) == nil then
			return false
		end
	end
	return DataManager:SetValue(player, `{root}.{weaponId}`, value) ~= nil
end

function WeaponUpgradeService:AddXp(player: Player, weaponId: string, amount: number)
	local gained = math.floor(amount)
	if gained <= 0 or not WeaponConfig.Weapons[weaponId] or not PlayerProfile.IsLoaded(player) then
		return
	end
	local current: number = self:Xp(player, weaponId)
	if writeEntry(player, "WeaponXp", weaponId, current + gained) then
		xpChanged[player] = true
	end
end

-- The level an upgrade of this weapon would reach, or nil and why it can't be upgraded.
function WeaponUpgradeService:NextLevel(player: Player, weaponId: string): (number?, string?)
	if not PlayerProfile.IsLoaded(player) then
		return nil, "Your data is still loading"
	end
	local weapon = WeaponConfig.Weapons[weaponId]
	if not weapon then
		return nil, "Unknown weapon"
	end
	if not Arsenal.Has(player, weapon) then
		return nil, if weapon.paid then "Get it from the War Crate" else `Unlocks at level {weapon.unlockLevel}`
	end
	local current: number = self:Level(player, weaponId)
	if not WeaponLevel.XpForNext(current) then
		return nil, "Already at max level"
	end
	return current + 1, nil
end

function WeaponUpgradeService:_upgrade(player: Player, weaponId: string): (number?, string?)
	local level: number?, reason: string? = self:NextLevel(player, weaponId)
	if not level then
		return nil, reason
	end
	local needed = WeaponLevel.XpForNext(level - 1) :: number
	local xp = self:Xp(player, weaponId)
	if xp < needed then
		return nil, `Needs {needed - xp} more weapon XP`
	end
	if not writeEntry(player, "WeaponLevels", weaponId, level) then
		return nil, "Upgrade failed, try again"
	end
	GameEvents.WeaponUpgraded:Fire(player, weaponId, level)
	return level, nil
end

-- The next star of a max-level weapon: needs the star's total XP, then costs its medals.
function WeaponUpgradeService:_ascend(player: Player, weaponId: string): (number?, string?)
	if not PlayerProfile.IsLoaded(player) then
		return nil, "Your data is still loading"
	end
	if self:Level(player, weaponId) < WeaponUpgradeConfig.MaxLevel then
		return nil, `Reach level {WeaponUpgradeConfig.MaxLevel} first`
	end
	local current = self:Stars(player)[weaponId] or 0
	local star = WeaponUpgradeConfig.Stars[current + 1]
	if not star then
		return nil, "Already at max stars"
	end
	local xp = self:Xp(player, weaponId)
	if xp < star.xp then
		return nil, `Needs {star.xp - xp} more weapon XP`
	end
	if not Loader.InventoryService:TakeMedals(player, star.medals, `WeaponStar:{weaponId}`) then
		return nil, `Needs {star.medals} Medals`
	end
	if not writeEntry(player, "WeaponStars", weaponId, current + 1) then
		Loader.InventoryService:AddMedals(player, star.medals, "UpgradeRefund")
		return nil, "Ascend failed, try again"
	end
	GameEvents.WeaponAscended:Fire(player, weaponId, current + 1)
	return current + 1, nil
end

-- A Robux upgrade: the next level without the XP. Never yields, so it is safe inside a receipt grant.
function WeaponUpgradeService:GrantPaidLevel(player: Player, weaponId: string): number?
	local level = self:NextLevel(player, weaponId)
	if not level or not writeEntry(player, "WeaponLevels", weaponId, level) then
		return nil
	end
	GameEvents.WeaponUpgraded:Fire(player, weaponId, level)
	self:SendLevels(player)
	UpgradeResult:FireClient(player, { ok = true, weaponId = weaponId, level = level })
	return level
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

	if payload.ascend == true then
		local stars, reason = self:_ascend(player, weaponId)
		self:SendLevels(player)
		UpgradeResult:FireClient(player, { ok = stars ~= nil, weaponId = weaponId, stars = stars, reason = reason })
		return
	end
	local level, reason = self:_upgrade(player, weaponId)
	self:SendLevels(player)
	UpgradeResult:FireClient(player, { ok = level ~= nil, weaponId = weaponId, level = level, reason = reason })
end

function WeaponUpgradeService:Init() end

function WeaponUpgradeService:Start()
	UpgradeWeapon.OnServerEvent:Connect(function(player: Player, payload: any)
		self:_onUpgrade(player, payload)
	end)
	GameEvents.WeaponDamage:Connect(function(player: Player, weaponId: string, amount: number)
		self:AddXp(player, weaponId, amount)
	end)
	-- XP is pushed once per round instead of on every hit.
	GameEvents.RoundEnded:Connect(function()
		for player in xpChanged do
			if player.Parent then
				self:SendLevels(player)
			end
		end
		table.clear(xpChanged)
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
		xpChanged[player] = nil
	end)
end

return WeaponUpgradeService
