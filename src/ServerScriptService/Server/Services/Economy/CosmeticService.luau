--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local EquipLoadout = Packet("EquipLoadout")
local Notify = Packet("Notify")

local EQUIP_GAP = 0.25
-- Skins that used to unlock at these levels and are now won from skin crates. A player who had already reached the
-- level owned it through the level alone, so they keep it as a real ownership.
local FORMER_LEVEL_SKINS: { [string]: number } = { Wooden = 6, Pencil = 18, Snow = 38, Roadwork = 70, Scrapyard = 2 }
-- Former level skins that the level now pays as a crate: whoever still holds the crate gets the skin by opening it.
local LEVEL_CRATES: { [string]: string } = { Scrapyard = "LevelUpCrate" }

export type Kind = "Skin" | "Explosion" | "Sticker"
type SlotKind = "Skin" | "Explosion"

local STICKERS_KEY = "OwnedStickers"

type Slot = {
	owned: string,
	equipped: string,
	attribute: string,
	default: string,
	items: { { id: string, free: boolean, unlockLevel: number? } },
	exists: (id: any) -> boolean,
}

local SLOTS: { [SlotKind]: Slot } = {
	Skin = {
		owned = "OwnedSkins",
		equipped = "EquippedSkin",
		attribute = "SkinId",
		default = SkinConfig.Default,
		items = SkinConfig.Skins :: any,
		exists = SkinConfig.Exists,
	},
	Explosion = {
		owned = "OwnedExplosions",
		equipped = "EquippedExplosion",
		attribute = "ExplosionId",
		default = ExplosionConfig.Default,
		items = ExplosionConfig.Explosions :: any,
		exists = ExplosionConfig.Exists,
	},
}

local WATCHED_ROOTS = {
	OwnedStickers = true,
	OwnedSkins = true,
	OwnedExplosions = true,
	EquippedSkin = true,
	EquippedExplosion = true,
	Xp = true,
}

local CosmeticService = {}

local log = Log.new("CosmeticService")
local lastEquip: { [Player]: number } = {}
local pendingSync: { [Player]: boolean } = {}

local function ownsIn(data: any, slot: Slot, id: string): boolean
	if not slot.exists(id) then
		return false
	end
	for _, item in slot.items do
		if item.id ~= id then
			continue
		end
		if item.unlockLevel then
			if (PlayerLevel.FromXp(tonumber(data.Xp) or 0)) >= item.unlockLevel then
				return true
			end
		elseif item.free then
			return true
		end
	end
	local owned = data[slot.owned]
	return type(owned) == "table" and owned[id] == true
end

local function equippedIn(data: any, slot: Slot): string
	local id = data[slot.equipped]
	if type(id) == "string" and ownsIn(data, slot, id) then
		return id
	end
	return slot.default
end

local function listFor(data: any, slot: Slot, equipped: string): { any }
	local rows = {}
	for _, item in slot.items do
		table.insert(rows, { id = item.id, owned = ownsIn(data, slot, item.id), equipped = item.id == equipped })
	end
	return rows
end

-- Stickers have no equip slot: every owned one can be sent in a match.
local function ownsSticker(data: any, id: string): boolean
	local sticker = StickerConfig.Get(id)
	if not sticker then
		return false
	end
	local owned = data[STICKERS_KEY]
	return sticker.free == true or (type(owned) == "table" and owned[id] == true)
end

local function stickerRows(data: any): { any }
	local rows = {}
	for _, sticker in StickerConfig.List do
		table.insert(rows, { id = sticker.id, owned = ownsSticker(data, sticker.id) })
	end
	return rows
end

function CosmeticService:Owns(player: Player, kind: Kind, id: string): boolean
	local data = PlayerProfile.Get(player)
	if kind == "Sticker" then
		return data ~= nil and ownsSticker(data, id)
	end
	local slot = SLOTS[kind :: SlotKind]
	return data ~= nil and slot ~= nil and ownsIn(data, slot, id)
end

function CosmeticService:Equipped(player: Player, kind: SlotKind): string
	local data = PlayerProfile.Get(player)
	local slot = SLOTS[kind]
	return if data then equippedIn(data, slot) else slot.default
end

function CosmeticService:SendSnapshot(player: Player)
	local data = PlayerProfile.Get(player)
	if not data then
		return
	end
	local skin = equippedIn(data, SLOTS.Skin)
	local explosion = equippedIn(data, SLOTS.Explosion)
	CosmeticsSnapshot:FireClient(player, {
		skins = listFor(data, SLOTS.Skin, skin),
		explosions = listFor(data, SLOTS.Explosion, explosion),
		stickers = stickerRows(data),
		equippedSkin = skin,
		equippedExplosion = explosion,
	})
end

-- Repairs a saved equip that is unknown or no longer owned, then mirrors the result onto the Player
-- attributes every client reads to draw this player's tank and blasts.
function CosmeticService:_sync(player: Player)
	local data = PlayerProfile.Get(player)
	if not data then
		return
	end
	for _, slot in SLOTS do
		local equipped = equippedIn(data, slot)
		if data[slot.equipped] ~= equipped then
			Loader.DataManager:SetValue(player, slot.equipped, equipped)
		end
		player:SetAttribute(slot.attribute, equipped)
	end
	self:SendSnapshot(player)
end

function CosmeticService:_queueSync(player: Player)
	if pendingSync[player] then
		return
	end
	pendingSync[player] = true
	task.defer(function()
		pendingSync[player] = nil
		if player.Parent then
			self:_sync(player)
		end
	end)
end

function CosmeticService:Equip(player: Player, kind: any, id: any): (boolean, string?)
	local slot = if type(kind) == "string" then SLOTS[kind :: SlotKind] else nil
	if not slot or type(id) ~= "string" or #id > 64 then
		log:Warn("a client asked to equip a malformed %s; refused", string.sub(tostring(kind), 1, 32))
		return false, "Unknown item"
	end
	local data = PlayerProfile.Get(player)
	if not data then
		return false, "Your data is still loading"
	end
	if not slot.exists(id) then
		log:Warn("a client asked to equip unknown %s %s; refused", kind, id)
		return false, "Unknown item"
	end
	if not ownsIn(data, slot, id) then
		return false, "You don't own that yet"
	end
	if Loader.RoundService:IsInRound(player) then
		return false, "You can change your look after this match"
	end
	if data[slot.equipped] ~= id then
		Loader.DataManager:SetValue(player, slot.equipped, id)
	end
	self:_queueSync(player)
	return true, nil
end

function CosmeticService:_onEquip(player: Player, payload: any)
	local now = os.clock()
	if now - (lastEquip[player] or 0) < EQUIP_GAP then
		return
	end
	lastEquip[player] = now
	if type(payload) ~= "table" then
		return
	end
	local ok, reason = self:Equip(player, payload.kind, payload.id)
	if not ok then
		Notify:FireClient(player, { text = reason or "That didn't work", kind = "error" })
		self:SendSnapshot(player)
	end
end

function CosmeticService:_keepFormerLevelSkins(player: Player)
	local inventory = Loader.InventoryService
	local level = PlayerLevel.FromXp(tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0)
	for id, unlockLevel in FORMER_LEVEL_SKINS do
		local crate = LEVEL_CRATES[id]
		local unopened = inventory and crate and inventory:ItemCount(player, crate) > 0
		if inventory and level >= unlockLevel and not unopened then
			inventory:GrantCosmetic(player, "Skin", id)
		end
	end
end

function CosmeticService:Init() end

function CosmeticService:Start()
	PlayerProfile.OnLoaded(function(player: Player)
		self:_keepFormerLevelSkins(player)
		self:_sync(player)
	end)
	Loader.DataManager.Changed:Connect(function(player: Player, path: string)
		if typeof(player) ~= "Instance" or type(path) ~= "string" then
			return
		end
		if WATCHED_ROOTS[string.split(path, ".")[1]] then
			self:_queueSync(player)
		end
	end)
	PacketGuard.connect(RequestCosmetics, "RequestCosmetics", 1, function(player: Player)
		self:SendSnapshot(player)
	end)
	EquipLoadout.OnServerEvent:Connect(function(player: Player, payload: any)
		self:_onEquip(player, payload)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastEquip[player] = nil
		pendingSync[player] = nil
	end)
end

return CosmeticService
