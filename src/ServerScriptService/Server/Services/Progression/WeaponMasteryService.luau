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
local MasteryConfig = require(ReplicatedStorage.Shared.Config.Progression.MasteryConfig)

local MasteryState = Packet("MasteryState")
local ClaimMastery = Packet("ClaimMastery")
local Notify = Packet("Notify")

local CLAIM_GAP = 0.4
local MAX_ID_LENGTH = 64
-- There is no request packet, so the join-time push is repeated in case it lands before the client listens.
local RESEND_DELAYS = { 3, 10 }

local WeaponMasteryService = {}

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
		return DataManager:SetValue(player, `WeaponMastery.{weaponId}`, { Tier = 0, Damage = 0, Kills = 0 }) ~= nil
	end
	return true
end

-- { tier = tiers claimed, Uses, Damage, Kills } for one weapon.
function WeaponMasteryService:Progress(player: Player, weaponId: string): { [string]: number }
	local DataManager = Loader.DataManager
	local entry = DataManager:GetValue(player, `WeaponMastery.{weaponId}`)
	local saved = if type(entry) == "table" then entry else {}
	return {
		tier = math.clamp(count(saved.Tier), 0, #MasteryConfig.Tiers),
		Uses = count(DataManager:GetValue(player, `WeaponUses.{weaponId}`)),
		Damage = count(saved.Damage),
		Kills = count(saved.Kills),
	}
end

-- Mastery tiers claimed across every weapon.
function WeaponMasteryService:TiersClaimed(player: Player): number
	local saved = Loader.DataManager:GetValue(player, "WeaponMastery")
	local total = 0
	if type(saved) == "table" then
		for id, entry in saved do
			if WeaponConfig.Weapons[id] and type(entry) == "table" then
				total += math.clamp(count(entry.Tier), 0, #MasteryConfig.Tiers)
			end
		end
	end
	return total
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
	if damage > 0 then
		DataManager:AdjustValue(player, `WeaponMastery.{weaponId}.Damage`, math.floor(damage))
	end
	if killed then
		DataManager:AdjustValue(player, `WeaponMastery.{weaponId}.Kills`, 1)
	end
	changed[player] = true
end

function WeaponMasteryService:_claim(player: Player, weaponId: string): string?
	local weapon = WeaponConfig.Weapons[weaponId]
	if not weapon or not Arsenal.Has(player, weapon) then
		return "You don't have that weapon"
	end
	local progress: { [string]: number } = self:Progress(player, weaponId)
	local tier = MasteryConfig.Tiers[progress.tier + 1]
	if not tier then
		return "Mastery complete"
	end
	if progress[tier.stat] < tier.goal then
		return "Not done yet"
	end
	if not ensureEntry(player, weaponId) then
		return "Try again"
	end
	-- The tier is marked first so a failed grant can never be claimed twice; Grant never yields.
	if Loader.DataManager:SetValue(player, `WeaponMastery.{weaponId}.Tier`, progress.tier + 1) == nil then
		return "Try again"
	end
	Loader.InventoryService:Grant(player, tier.grants, `Mastery:{weaponId}:{progress.tier + 1}`)
	Loader.InventoryService:SendInventory(player)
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
