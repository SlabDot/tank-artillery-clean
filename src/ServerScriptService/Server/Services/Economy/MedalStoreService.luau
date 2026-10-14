--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local MedalPrice = require("@game/ReplicatedStorage/Shared/Util/Data/MedalPrice")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local BuyWithMedals = Packet("BuyWithMedals")
local BuyWithMedalsResult = Packet("BuyWithMedalsResult")
local Notify = Packet("Notify")

-- Accounts that may not buy crates buy what the crates drop outright, for Medals (MedalPriceConfig). Accounts that
-- can open crates get them from crates instead, so this store is closed to them.
local KINDS: { [string]: boolean } = { Weapon = true, Explosion = true, Skin = true }
local MIN_GAP = 0.5

local log = Log.new("MedalStoreService")

local MedalStoreService = {}

local lastBuy: { [Player]: number } = {}

local function owns(player: Player, kind: string, id: string): boolean
	local Inventory = Loader.InventoryService
	if kind == "Weapon" then
		return Inventory:OwnsWeapon(player, id)
	end
	return Inventory:Owns(player, kind, id)
end

local function grant(player: Player, kind: string, id: string): boolean
	local Inventory = Loader.InventoryService
	if kind == "Weapon" then
		return Inventory:GrantWeapon(player, id)
	end
	return Inventory:GrantCosmetic(player, kind, id)
end

local function nameOf(kind: string, id: string): string
	local item: { name: string }? = if kind == "Weapon"
		then WeaponConfig.Weapons[id]
		elseif kind == "Explosion" then ExplosionConfig.Get(id)
		else SkinConfig.Get(id)
	return if item then item.name else id
end

-- Ok, or the reason it was refused. Medals are only taken once everything else checks out, and come back if the
-- grant then fails.
function MedalStoreService:Buy(player: Player, kind: string, id: string): (boolean, string?)
	if player:GetAttribute("DataLoaded") ~= true then
		return false, "Still loading, try again"
	end
	if RandomItemPolicy.IsAllowed(player) then
		return false, "Get this from crates"
	end
	local price = MedalPrice.Of(kind, id)
	if not price then
		return false, "This item can't be bought"
	end
	if owns(player, kind, id) then
		return false, "You already own this"
	end
	local reason = `MedalStore:{kind}:{id}`
	if not Loader.CurrencyService:Spend(player, "Medals", price, reason) then
		log:Debug("%s can't afford %s:%s (%d Medals)", player.Name, kind, id, price)
		return false, "Not enough Medals"
	end
	if not grant(player, kind, id) then
		if not Loader.CurrencyService:Grant(player, "Medals", price, `{reason}:Refund`) then
			log:Error("%s:%s unlock and %d Medal refund failed for %s (%d)", kind, id, price, player.Name, player.UserId)
			return false, "Couldn't unlock it"
		end
		log:Error("%s:%s unlock failed for %s (%d); %d Medals refunded", kind, id, player.Name, player.UserId, price)
		return false, "Couldn't unlock it, Medals refunded"
	end
	return true
end

function MedalStoreService:Init() end

function MedalStoreService:Start()
	BuyWithMedals.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.kind) ~= "string" or type(data.id) ~= "string" then
			log:WarnOnce(`payload:{player.UserId}`, "%s (%d) sent a malformed BuyWithMedals", player.Name, player.UserId)
			return
		end
		if not KINDS[data.kind] or #data.id > 64 then
			local kind = string.sub(data.kind, 1, 32)
			log:WarnOnce(`kind:{player.UserId}`, "%s (%d) asked for unsellable %s", player.Name, player.UserId, kind)
			return
		end
		local now = os.clock()
		if now - (lastBuy[player] or 0) < MIN_GAP then
			BuyWithMedalsResult:FireClient(player, { ok = false, kind = data.kind, id = data.id, reason = "Slow down" })
			return
		end
		lastBuy[player] = now
		local ok, reason = self:Buy(player, data.kind, data.id)
		BuyWithMedalsResult:FireClient(player, { ok = ok, kind = data.kind, id = data.id, reason = reason })
		if ok then
			Notify:FireClient(player, { text = `Unlocked {nameOf(data.kind, data.id)}!`, kind = "success" })
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastBuy[player] = nil
	end)
end

return MedalStoreService
