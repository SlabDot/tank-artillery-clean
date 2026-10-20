--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local Arsenal = require("@game/ServerScriptService/Modules/Weapons/Arsenal")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local InventoryUpdate = Packet("InventoryUpdate")
local RequestInventory = Packet("RequestInventory")

local PUSH_DELAY = 0.1
local WATCHED_ROOTS = { Medals = true, Keys = true, Items = true, CoinBoostUntil = true, XpBoostUntil = true }
local OWNED_KEYS = { Skin = "OwnedSkins", Explosion = "OwnedExplosions", Sticker = "OwnedStickers" }
local COSMETIC_EXISTS: { [string]: (id: string) -> boolean } = {
	Skin = SkinConfig.Exists,
	Explosion = ExplosionConfig.Exists,
	Sticker = function(id: string): boolean
		return StickerConfig.Get(id) ~= nil
	end,
}

export type Reward = { kind: string, id: string, amount: number, duplicate: boolean? }

local InventoryService = {}

local log = Log.new("InventoryService")
local pushScheduled: { [Player]: boolean } = {}

local function data(player: Player): any
	return PlayerProfile.Get(player)
end

local function isCount(amount: number): boolean
	return type(amount) == "number" and amount > 0 and amount < math.huge and amount == math.floor(amount)
end

function InventoryService:ItemCount(player: Player, itemId: string): number
	local profile = data(player)
	local items = profile and profile.Items
	return if type(items) == "table" then tonumber(items[itemId]) or 0 else 0
end

function InventoryService:AddItem(player: Player, itemId: string, amount: number): boolean
	if not CrateConfig.Items[itemId] or not isCount(amount) then
		log:Error(
			"AddItem refused %s x%s: unknown item or bad count; nothing given",
			tostring(itemId),
			tostring(amount)
		)
		return false
	end
	if not data(player) then
		return false
	end
	local count = self:ItemCount(player, itemId) + math.floor(amount)
	return Loader.DataManager:SetValue(player, `Items.{itemId}`, count) ~= nil
end

function InventoryService:TakeItem(player: Player, itemId: string, amount: number): boolean
	local count = self:ItemCount(player, itemId)
	if not isCount(amount) then
		log:Error("TakeItem refused %s x%s: bad count; nothing taken", tostring(itemId), tostring(amount))
		return false
	end
	if count < amount then
		return false
	end
	local left = count - amount
	return Loader.DataManager:SetValue(player, `Items.{itemId}`, if left > 0 then left else nil) ~= nil
end

function InventoryService:Keys(player: Player): number
	local profile = data(player)
	return if profile then tonumber(profile.Keys) or 0 else 0
end

function InventoryService:TakeKeys(player: Player, amount: number, reason: string): boolean
	if amount <= 0 then
		return true
	end
	if not isCount(amount) then
		log:Error("taking keys for %s refused: bad count %s; nothing taken", tostring(reason), tostring(amount))
		return false
	end
	if self:Keys(player) < amount or Loader.DataManager:AdjustValue(player, "Keys", -amount) == nil then
		return false
	end
	Loader.AnalyticsService:LogCurrencySink(player, amount, reason, "Keys")
	return true
end

-- Counts level unlocks too, so a crate pays the duplicate rule for an explosion the level already gave.
function InventoryService:Owns(player: Player, kind: string, id: string): boolean
	return OWNED_KEYS[kind] ~= nil and Loader.CosmeticService:Owns(player, kind :: any, id)
end

-- False when already owned, so the caller can pay the duplicate rule instead.
function InventoryService:GrantCosmetic(player: Player, kind: string, id: string): boolean
	local key = OWNED_KEYS[kind]
	if not key or not COSMETIC_EXISTS[kind](id) then
		log:Error("GrantCosmetic refused unknown %s %s; nothing given", tostring(kind), tostring(id))
		return false
	end
	if not data(player) or self:Owns(player, kind, id) then
		return false
	end
	return Loader.DataManager:SetValue(player, `{key}.{id}`, true) ~= nil
end

function InventoryService:OwnsWeapon(player: Player, weaponId: string): boolean
	local weapon = WeaponConfig.Weapons[weaponId]
	return weapon ~= nil and Arsenal.Has(player, weapon)
end

-- False when already owned, so the caller can pay the duplicate rule instead.
function InventoryService:GrantWeapon(player: Player, weaponId: string): boolean
	local weapon = WeaponConfig.Weapons[weaponId]
	local profile = data(player)
	if not weapon or not profile or Arsenal.Has(player, weapon) then
		return false
	end
	if type(profile.OwnedWeapons) ~= "table" and Loader.DataManager:SetValue(player, "OwnedWeapons", {}) == nil then
		return false
	end
	return Loader.DataManager:SetValue(player, `OwnedWeapons.{weaponId}`, true) ~= nil
end

function InventoryService:CoinBoostSecondsLeft(player: Player): number
	local profile = data(player)
	local untilTime = profile and tonumber(profile.CoinBoostUntil) or 0
	return math.max(0, untilTime - os.time())
end

function InventoryService:CoinBoostMultiplier(player: Player): number
	return if self:CoinBoostSecondsLeft(player) > 0 then RewardsConfig.CoinBoost.Multiplier else 1
end

function InventoryService:AddCoinBoost(player: Player, seconds: number): boolean
	if seconds <= 0 or not data(player) then
		return false
	end
	local left = math.min(self:CoinBoostSecondsLeft(player) + seconds, RewardsConfig.CoinBoost.MaxSeconds)
	return Loader.DataManager:SetValue(player, "CoinBoostUntil", os.time() + left) ~= nil
end

function InventoryService:XpBoostSecondsLeft(player: Player): number
	local profile = data(player)
	local untilTime = profile and tonumber(profile.XpBoostUntil) or 0
	return math.max(0, untilTime - os.time())
end

function InventoryService:XpBoostMultiplier(player: Player): number
	return if self:XpBoostSecondsLeft(player) > 0 then RewardsConfig.XpBoost.Multiplier else 1
end

function InventoryService:AddXpBoost(player: Player, seconds: number): boolean
	if seconds <= 0 or not data(player) then
		return false
	end
	local left = math.min(self:XpBoostSecondsLeft(player) + seconds, RewardsConfig.XpBoost.MaxSeconds)
	return Loader.DataManager:SetValue(player, "XpBoostUntil", os.time() + left) ~= nil
end

function InventoryService:AddMedals(player: Player, amount: number, source: string?): boolean
	return amount > 0 and Loader.CurrencyService:Grant(player, "Medals", amount, source or "Reward")
end

function InventoryService:Medals(player: Player): number
	return tonumber(Loader.DataManager:GetValue(player, "Medals")) or 0
end

-- All or nothing: false (and nothing taken) when the balance is short. `reason` is the economy sku.
function InventoryService:TakeMedals(player: Player, amount: number, reason: string): boolean
	if amount <= 0 then
		return false
	end
	return Loader.CurrencyService:Spend(player, "Medals", amount, reason)
end

function InventoryService:GrantOne(player: Player, grant: RewardsConfig.Grant, source: string): boolean
	local amount = math.floor(tonumber(grant.amount) or 0)
	if amount <= 0 then
		return false
	end
	if grant.kind == "Medals" then
		return self:AddMedals(player, amount, source)
	elseif grant.kind == "Keys" then
		if Loader.DataManager:AdjustValue(player, "Keys", amount) == nil then
			return false
		end
		Loader.AnalyticsService:LogCurrencySource(player, amount, source, "Keys")
		return true
	elseif grant.kind == "Item" then
		return grant.id ~= nil and self:AddItem(player, grant.id, amount)
	elseif grant.kind == "CoinBoost" then
		return self:AddCoinBoost(player, amount)
	elseif grant.kind == "XpBoost" then
		return self:AddXpBoost(player, amount)
	end
	log:Error("unknown grant kind %s from %s; not granted", tostring(grant.kind), source)
	return false
end

-- Never yields, so it is safe inside a receipt grant.
function InventoryService:Grant(player: Player, grants: { RewardsConfig.Grant }, source: string): { Reward }?
	if not PlayerProfile.IsLoaded(player) then
		return nil
	end
	local rewards: { Reward } = {}
	for _, grant in grants do
		if self:GrantOne(player, grant, source) then
			table.insert(rewards, { kind = grant.kind, id = grant.id or grant.kind, amount = grant.amount })
		end
	end
	return rewards
end

function InventoryService:Snapshot(player: Player): { [string]: any }?
	local profile = data(player)
	if not profile then
		return nil
	end
	local items = {}
	if type(profile.Items) == "table" then
		for itemId, count in profile.Items do
			if type(itemId) == "string" and type(count) == "number" and count > 0 then
				items[itemId] = count
			end
		end
	end
	return {
		medals = tonumber(profile.Medals) or 0,
		keys = tonumber(profile.Keys) or 0,
		items = items,
		coinBoostUntil = tonumber(profile.CoinBoostUntil) or 0,
		coinBoostLeft = self:CoinBoostSecondsLeft(player),
		xpBoostLeft = self:XpBoostSecondsLeft(player),
	}
end

function InventoryService:SendInventory(player: Player)
	if pushScheduled[player] then
		return
	end
	pushScheduled[player] = true
	task.delay(PUSH_DELAY, function()
		pushScheduled[player] = nil
		local snapshot = if player.Parent then self:Snapshot(player) else nil
		if snapshot then
			InventoryUpdate:FireClient(player, snapshot)
		end
	end)
end

function InventoryService:Init() end

function InventoryService:Start()
	PacketGuard.connect(RequestInventory, "RequestInventory", 1, function(player)
		self:SendInventory(player)
	end)
	Loader.DataManager.Changed:Connect(function(player: Player, path: string)
		local root = string.split(path, ".")[1]
		if WATCHED_ROOTS[root] then
			self:SendInventory(player)
		end
	end)
	PlayerProfile.OnLoaded(function(player)
		self:SendInventory(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		pushScheduled[player] = nil
	end)
end

return InventoryService
