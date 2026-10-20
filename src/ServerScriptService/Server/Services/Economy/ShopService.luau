--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ShopConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/ShopConfig")

local ShopSnapshot = Packet("ShopSnapshot")
local RequestShop = Packet("RequestShop")
local BuyShopItem = Packet("BuyShopItem")
local ShopResult = Packet("ShopResult")
local EquipCosmetic = Packet("EquipCosmetic")
local Notify = Packet("Notify")

local ACTION_GAP = 0.3

local ShopService = {}

local log = Log.new("ShopService")
local entries: { [string]: ShopConfig.Entry } = {}
local lastAction: { [Player]: number } = {}
local snapshotQueued: { [Player]: boolean } = {}
-- Slots some shop entry equips into; unequipping names one, and anything else is a forged path.
local EQUIP_SLOTS: { [string]: boolean } = {}

for _, category in ShopConfig.Categories do
	for _, entry in category.entries do
		entries[entry.id] = entry
		if type(entry.slot) == "string" then
			EQUIP_SLOTS[entry.slot] = true
		end
	end
end

local function profileData(player: Player): any
	return PlayerProfile.Get(player)
end

local function throttled(player: Player): boolean
	local now = os.clock()
	if now - (lastAction[player] or 0) < ACTION_GAP then
		return true
	end
	lastAction[player] = now
	return false
end

function ShopService:FindEntry(entryId: string): ShopConfig.Entry?
	return entries[entryId]
end

function ShopService:RequirementMet(player: Player, requirement: ShopConfig.Requirement): boolean
	local data = profileData(player)
	if not data then
		return false
	end
	if requirement.stat then
		local value = type(data.Stats) == "table" and data.Stats[requirement.stat] or 0
		if (tonumber(value) or 0) < (requirement.atLeast or 0) then
			return false
		end
	end
	if requirement.rank then
		local RankService = Loader.RankService
		local rank = if RankService then RankService:GetRank(player) else 0
		if rank < requirement.rank then
			return false
		end
	end
	if requirement.gamepass then
		local MonetizationService = Loader.MonetizationService
		if not MonetizationService or not MonetizationService:OwnsGamepass(player, requirement.gamepass) then
			return false
		end
	end
	return true
end

function ShopService:Owns(player: Player, entry: ShopConfig.Entry): boolean
	if entry.kind == "Class" then
		return Loader.ClassService:Owns(player, entry.slot or entry.id)
	end
	local data = profileData(player)
	return data ~= nil and type(data.OwnedCosmetics) == "table" and data.OwnedCosmetics[entry.id] == true
end

function ShopService:Buy(player: Player, entryId: string): (boolean, string?)
	local entry = entries[entryId]
	if not entry then
		log:Warn("a client asked to buy unknown shop entry %s; refused", tostring(entryId))
		return false, "UnknownEntry"
	end
	if not PlayerProfile.IsLoaded(player) then
		return false, "NotLoaded"
	end
	if self:Owns(player, entry) then
		return false, "Owned"
	end
	if entry.requirement and not self:RequirementMet(player, entry.requirement) then
		Notify:FireClient(player, { text = entry.requirement.text, kind = "error" })
		return false, "Locked"
	end
	if entry.price > 0 and not Loader.CurrencyService:Spend(player, "Medals", entry.price, `Shop:{entry.id}`) then
		Notify:FireClient(player, { text = "Not enough medals.", kind = "error" })
		return false, "CannotAfford"
	end

	-- The medals are already gone, so a failed grant must hand them back.
	local granted = if entry.kind == "Class"
		then Loader.ClassService:Grant(player, entry.slot or entry.id)
		else Loader.DataManager:SetValue(player, `OwnedCosmetics.{entry.id}`, true) ~= nil
	if not granted then
		if entry.price > 0 and not Loader.CurrencyService:Grant(player, "Medals", entry.price, "ShopRefund") then
			log:Error(
				"granting shop entry %s failed and so did the %d Medal refund; the Medals are lost",
				entry.id,
				entry.price
			)
		else
			log:Error("granting shop entry %s failed; refunded %d Medals", entry.id, entry.price)
		end
		return false, "GrantFailed"
	end

	GameEvents.ShopPurchase:Fire(player, entry.id, entry.price)
	Notify:FireClient(player, { text = `Unlocked {entry.name}!`, kind = "success" })
	self:SendSnapshot(player)
	return true, nil
end

function ShopService:Equip(player: Player, slot: string, cosmeticId: string): (boolean, string?)
	local data = profileData(player)
	if not data or type(data.EquippedCosmetics) ~= "table" then
		return false, "NotLoaded"
	end
	if cosmeticId == "" then
		if not EQUIP_SLOTS[slot] then
			log:Warn("a client asked to unequip unknown slot %s; refused", tostring(slot))
			return false, "WrongSlot"
		end
		Loader.DataManager:SetValue(player, `EquippedCosmetics.{slot}`, nil)
		self:SendSnapshot(player)
		return true, nil
	end
	local entry = entries[cosmeticId]
	if not entry or entry.kind == "Class" or entry.slot ~= slot then
		log:Warn(
			"a client asked to equip %s in slot %s, which doesn't fit; refused",
			tostring(cosmeticId),
			tostring(slot)
		)
		return false, "WrongSlot"
	end
	if not self:Owns(player, entry) then
		return false, "NotOwned"
	end
	Loader.DataManager:SetValue(player, `EquippedCosmetics.{slot}`, cosmeticId)
	self:SendSnapshot(player)
	return true, nil
end

function ShopService:SendSnapshot(player: Player)
	local data = profileData(player)
	if not data then
		return
	end
	local equipped = if type(data.EquippedCosmetics) == "table" then data.EquippedCosmetics else {}
	local categories = {}
	for _, category in ShopConfig.Categories do
		local rows = {}
		for _, entry in category.entries do
			table.insert(rows, {
				id = entry.id,
				name = entry.name,
				kind = entry.kind,
				slot = entry.slot,
				price = entry.price,
				owned = self:Owns(player, entry),
				locked = entry.requirement ~= nil and not self:RequirementMet(player, entry.requirement),
				requirement = if entry.requirement then entry.requirement.text else nil,
				equipped = entry.slot ~= nil and equipped[entry.slot] == entry.id,
			})
		end
		table.insert(categories, { id = category.id, name = category.name, order = category.order, entries = rows })
	end
	local ownedSkins = {}
	if type(data.OwnedSkins) == "table" then
		for skinId, owned in data.OwnedSkins do
			if owned == true then
				ownedSkins[skinId] = true
			end
		end
	end
	ShopSnapshot:FireClient(player, {
		categories = categories,
		premium = { paidRandomAllowed = RandomItemPolicy.IsAllowed(player), ownedSkins = ownedSkins },
	})
end

function ShopService:Init() end

function ShopService:Start()
	PacketGuard.connect(RequestShop, "RequestShop", 1, function(player)
		self:SendSnapshot(player)
	end)

	BuyShopItem.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.entryId) ~= "string" or throttled(player) then
			return
		end
		local ok, reason = self:Buy(player, data.entryId)
		ShopResult:FireClient(player, { entryId = data.entryId, ok = ok, reason = reason })
	end)

	EquipCosmetic.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.slot) ~= "string" or type(data.cosmeticId) ~= "string" then
			return
		end
		if throttled(player) then
			return
		end
		local ok, reason = self:Equip(player, data.slot, data.cosmeticId)
		ShopResult:FireClient(player, { entryId = data.cosmeticId, ok = ok, reason = reason })
	end)

	-- Deferred and coalesced: Changed fires inside receipt grants, which must not yield, and a
	-- 100-crate purchase changes OwnedSkins many times in one go.
	Loader.DataManager.Changed:Connect(function(player: Player, path: string)
		if snapshotQueued[player] or string.split(path, ".")[1] ~= "OwnedSkins" then
			return
		end
		snapshotQueued[player] = true
		task.defer(function()
			snapshotQueued[player] = nil
			if player.Parent then
				self:SendSnapshot(player)
			end
		end)
	end)
	PlayerProfile.OnLoaded(function(player)
		RandomItemPolicy.IsAllowed(player)
	end)
	-- An admin flipping /lootbox swaps the shop between its crate and crate-free versions at once.
	RandomItemPolicy.Changed:Connect(function(player: Player)
		if player.Parent and player:GetAttribute("DataLoaded") == true then
			self:SendSnapshot(player)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastAction[player] = nil
		snapshotQueued[player] = nil
	end)
end

return ShopService
