--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local Arsenal = require("@game/ServerScriptService/Modules/Weapons/Arsenal")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

local SeenState = Packet("SeenState")
local MarkSeen = Packet("MarkSeen")
local RequestSeen = Packet("RequestSeen")

local SEEN_KEY = "SeenItems"
-- Today's Daily Challenges were looked at ("Daily:<day>"), so their badge stays off until the next day's.
local DAILY_KIND = "Daily"
-- Set once a profile's collection so far has been marked seen, so only what comes after it shows as NEW.
local READY_MARK = "_"
local MARK_GAP = 0.05
-- Saves that can add to what a player owns: weapons unlock with level, skins and explosions are granted.
local WATCHED: { [string]: boolean } =
	{ Xp = true, OwnedWeapons = true, OwnedSkins = true, OwnedExplosions = true, OwnedStickers = true }

-- Items owned but never looked at (their card never opened) carry a NEW badge on their tab and card. What a player
-- has seen is saved (SeenItems, "<Kind>:<id>" = true), so the badge outlives rejoins and match servers.
local SeenService = {}

local queued: { [Player]: boolean } = {}

-- `kind` is "Weapon", "Skin", "Explosion" or "Sticker".
local function owns(player: Player, kind: string, id: string): boolean
	if kind == "Weapon" then
		local weapon = WeaponConfig.Weapons[id]
		return weapon ~= nil and Arsenal.Has(player, weapon)
	end
	return Loader.InventoryService:Owns(player, kind, id)
end

-- Every id of `kind`, as a set: weapons are keyed by id, skins and explosions are lists.
local function catalogue(kind: string): { [string]: boolean }
	local ids: { [string]: boolean } = {}
	if kind == "Weapon" then
		for id in WeaponConfig.Weapons do
			ids[id] = true
		end
		return ids
	end
	local list: { any } = if kind == "Skin"
		then SkinConfig.Skins :: any
		elseif kind == "Sticker" then StickerConfig.List :: any
		else ExplosionConfig.Explosions :: any
	for _, entry in list do
		ids[entry.id] = true
	end
	return ids
end

local KINDS = { "Weapon", "Skin", "Explosion", "Sticker" }
-- Emotes are left unseen even in a collection marked on first load, so every player is shown how to send one
-- (the match's NEW EMOTE! nudge) until they open the emote panel.
local UNMARKED: { [string]: boolean } = { Sticker = true }

local function seenOf(player: Player): { [string]: boolean }?
	local seen = Loader.DataManager:GetValue(player, SEEN_KEY)
	return if type(seen) == "table" then seen else nil
end

local function mark(player: Player, kind: string, id: string)
	Loader.DataManager:SetValue(player, `{SEEN_KEY}.{kind}:{id}`, true)
end

local function dailySeen(seen: { [string]: boolean }): number?
	local latest: number? = nil
	for key in seen do
		local day = tonumber((string.match(key, `^{DAILY_KIND}:(%d+)$`)))
		if day and (latest == nil or day > latest) then
			latest = day
		end
	end
	return latest
end

-- Only today's mark is kept, so the saved table never grows a day at a time.
local function markDaily(player: Player, id: string)
	local seen = seenOf(player)
	local day = StageConfig.Day(os.time())
	if not seen or tonumber(id) ~= day then
		return
	end
	for key in table.clone(seen) do
		if string.match(key, `^{DAILY_KIND}:`) and key ~= `{DAILY_KIND}:{day}` then
			Loader.DataManager:SetValue(player, `{SEEN_KEY}.{key}`, nil)
		end
	end
	mark(player, DAILY_KIND, tostring(day))
end

-- A profile's first load marks everything it already has, or a returning player's whole collection reads NEW.
local function markCollection(player: Player)
	for _, kind in KINDS do
		if UNMARKED[kind] then
			continue
		end
		for id in catalogue(kind) do
			if owns(player, kind, id) then
				mark(player, kind, id)
			end
		end
	end
	Loader.DataManager:SetValue(player, `{SEEN_KEY}.{READY_MARK}`, true)
end

function SeenService:Send(player: Player)
	local seen = seenOf(player)
	if not player.Parent or not seen then
		return
	end
	local new: { [string]: { string } } = {}
	for _, kind in KINDS do
		local ids = {}
		for id in catalogue(kind) do
			if not seen[`{kind}:{id}`] and owns(player, kind, id) then
				table.insert(ids, id)
			end
		end
		new[kind] = ids
	end
	SeenState:FireClient(player, { new = new, daily = dailySeen(seen) })
end

local function queueSend(player: Player)
	if queued[player] then
		return
	end
	queued[player] = true
	task.defer(function()
		queued[player] = nil
		SeenService:Send(player)
	end)
end

function SeenService:Init() end

function SeenService:Start()
	PlayerProfile.OnLoaded(function(player)
		local seen = seenOf(player)
		if seen and not seen[READY_MARK] then
			markCollection(player)
		end
		self:Send(player)
	end)
	PacketGuard.connect(RequestSeen, "RequestSeen", 1, function(player)
		self:Send(player)
	end)
	-- A lost mark only means the badge stays until the card is opened again, so the guard alone is enough.
	PacketGuard.connect(MarkSeen, "MarkSeen", MARK_GAP, function(player, data: any)
		if type(data) ~= "table" or type(data.id) ~= "string" or type(data.kind) ~= "string" then
			return
		end
		local kind = data.kind
		if kind == DAILY_KIND then
			markDaily(player, data.id)
			return
		end
		if not table.find(KINDS, kind) or catalogue(kind)[data.id] == nil or not owns(player, kind, data.id) then
			return
		end
		mark(player, kind, data.id)
		queueSend(player)
	end)
	Loader.DataManager.Changed:Connect(function(player: Player, path: string)
		local root = string.match(path, "^[^%.]+")
		if root and WATCHED[root] and PlayerProfile.IsLoaded(player) then
			queueSend(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		queued[player] = nil
	end)
end

return SeenService
