--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local Arsenal = require("@game/ServerScriptService/Modules/Weapons/Arsenal")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local MasteryConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/MasteryConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local MasteryState = Packet("MasteryState")
local ClaimMastery = Packet("ClaimMastery")
local Notify = Packet("Notify")

local CLAIM_GAP = 0.4
local MAX_ID_LENGTH = 64
-- There is no request packet, so the join-time push is repeated in case it lands before the client listens.
local RESEND_DELAYS = { 3, 10 }

local WeaponMasteryService = {}

local log = Log.new("WeaponMasteryService")
local lastClaim: { [Player]: number } = {}
local changed: { [Player]: boolean } = {}

local function count(value: any): number
	return if type(value) == "number" and value == value then math.max(0, math.floor(value)) else 0
end

local function ensureEntry(player: Player, weaponId: string): boolean
	local DataManager = Loader.DataManager
	if type(DataManager:GetValue(player, "WeaponMastery")) ~= "table" then
		if DataManager:SetValue(player, "WeaponMastery", {}) == nil then
			return false
		end
	end
	if type(DataManager:GetValue(player, `WeaponMastery.{weaponId}`)) ~= "table" then
		return DataManager:SetValue(player, `WeaponMastery.{weaponId}`, { Damage = 0, Kills = 0 }) ~= nil
	end
	return true
end

-- Stars a weapon has, saved in WeaponStars (ArenaService reads them for the shell trail).
function WeaponMasteryService:Stars(player: Player, weaponId: string): number
	local value = Loader.DataManager:GetValue(player, `WeaponStars.{weaponId}`)
	return math.clamp(count(value), 0, #MasteryConfig.Stars)
end

-- Every weapon's stars, for the panels and the collection.
function WeaponMasteryService:AllStars(player: Player): { [string]: number }
	local saved = Loader.DataManager:GetValue(player, "WeaponStars")
	local stars = {}
	if type(saved) == "table" then
		for id, value in saved do
			if type(id) == "string" and WeaponConfig.Weapons[id] then
				stars[id] = math.clamp(count(value), 0, #MasteryConfig.Stars)
			end
		end
	end
	return stars
end

-- { stars, Uses, Damage, Kills } for one weapon.
function WeaponMasteryService:Progress(player: Player, weaponId: string): { [string]: number }
	local DataManager = Loader.DataManager
	local entry = DataManager:GetValue(player, `WeaponMastery.{weaponId}`)
	local saved = if type(entry) == "table" then entry else {}
	return {
		stars = self:Stars(player, weaponId),
		Uses = count(DataManager:GetValue(player, `WeaponUses.{weaponId}`)),
		Damage = count(saved.Damage),
		Kills = count(saved.Kills),
	}
end

function WeaponMasteryService:Send(player: Player)
	if not PlayerProfile.IsLoaded(player) then
		return
	end
	changed[player] = nil
	local weapons = {}
	for _, id in Arsenal.ForPlayer(player) do
		weapons[id] = self:Progress(player, id)
	end
	MasteryState:FireClient(player, { weapons = weapons })
end

function WeaponMasteryService:_record(player: Player, weaponId: string, damage: number, killed: boolean)
	if not WeaponConfig.Weapons[weaponId] or not PlayerProfile.IsLoaded(player) or not ensureEntry(player, weaponId) then
		return
	end
	local DataManager = Loader.DataManager
	if type(damage) == "number" and damage > 0 and damage < math.huge then
		DataManager:AdjustValue(player, `WeaponMastery.{weaponId}.Damage`, math.floor(damage))
	end
	if killed then
		DataManager:AdjustValue(player, `WeaponMastery.{weaponId}.Kills`, 1)
	end
	changed[player] = true
end

function WeaponMasteryService:_claim(player: Player, weaponId: string): string?
	if not PlayerProfile.IsLoaded(player) then
		return "Your data is still loading"
	end
	local weapon = WeaponConfig.Weapons[weaponId]
	if not weapon or not Arsenal.Has(player, weapon) then
		log:WarnOnce(
			`unowned:{player.UserId}`,
			"a client claimed mastery of unowned weapon %s; refused",
			tostring(weaponId)
		)
		return "You don't have that weapon"
	end
	local progress: { [string]: number } = self:Progress(player, weaponId)
	local earned = progress.stars + 1
	local star = MasteryConfig.Stars[earned]
	if not star then
		return "Every star earned"
	end
	if Loader.WeaponUpgradeService:Level(player, weaponId) < star.level then
		return `Upgrade {weapon.name} to LV {star.level} first`
	end
	for _, task in star.tasks do
		if progress[task.stat] < task.goal then
			return "Not done yet"
		end
	end
	local DataManager = Loader.DataManager
	if type(DataManager:GetValue(player, "WeaponStars")) ~= "table" and DataManager:SetValue(player, "WeaponStars", {}) == nil then
		return "Try again"
	end
	-- The star is saved first so a failed grant can never be claimed twice; Grant never yields.
	if DataManager:SetValue(player, `WeaponStars.{weaponId}`, earned) == nil then
		log:Warn("saving %s mastery star %d failed; nothing granted, the player is told to try again", weaponId, earned)
		return "Try again"
	end
	local paid = Loader.InventoryService:Grant(player, star.grants, `Mastery:{weaponId}:{earned}`)
	if not paid or #paid < #star.grants then
		local paidCount = if paid then #paid else 0
		log:Error(
			"%s mastery star %d paid %d of %d grants; the rest is lost",
			weaponId,
			earned,
			paidCount,
			#star.grants
		)
	end
	Loader.InventoryService:SendInventory(player)
	GameEvents.WeaponAscended:Fire(player, weaponId, earned)
	GameEvents.CollectionChanged:Fire(player)
	return nil
end

function WeaponMasteryService:Init() end

function WeaponMasteryService:Start()
	GameEvents.WeaponDamage:Connect(function(player: Player, weaponId: string, damage: number, killed: boolean)
		self:_record(player, weaponId, damage, killed == true)
	end)
	GameEvents.ShotFired:Connect(function(player: Player)
		changed[player] = true
	end)
	-- Progress is pushed once per round instead of on every hit.
	GameEvents.RoundEnded:Connect(function()
		for player in changed do
			if player.Parent then
				self:Send(player)
			end
		end
		table.clear(changed)
	end)
	ClaimMastery.OnServerEvent:Connect(function(player: Player, payload: any)
		if type(payload) ~= "table" or type(payload.weaponId) ~= "string" or #payload.weaponId > MAX_ID_LENGTH then
			return
		end
		local now = os.clock()
		if now - (lastClaim[player] or 0) < CLAIM_GAP then
			return
		end
		lastClaim[player] = now
		local reason = self:_claim(player, payload.weaponId)
		self:Send(player)
		if reason then
			Notify:FireClient(player, { text = reason, kind = "error" })
		end
	end)
	PlayerProfile.OnLoaded(function(player: Player)
		self:Send(player)
		for _, delay in RESEND_DELAYS do
			task.delay(delay, function()
				if player.Parent then
					self:Send(player)
				end
			end)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastClaim[player] = nil
		changed[player] = nil
	end)
end

return WeaponMasteryService
