--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")

local PlayerStats = Packet("PlayerStats")
local RequestPlayerStats = Packet("RequestPlayerStats")

local REQUEST_GAP = 1
-- The client paces its lobby by how many matches the player has played (LobbyPaceConfig).
local MATCHES_ATTRIBUTE = "MatchesPlayed"
local MATCHES_PATH = "Stats.MatchesPlayed"
local TOP_WEAPONS = 5
-- The Profile page is pushed a fresh snapshot this long after any of these saved values change, so it is already
-- current when opened after a match; changes within the wait (every shot's weapon use) share one push.
local PUSH_DELAY = 0.5
local PUSH_ROOTS: { [string]: boolean } = {
	Stats = true,
	Xp = true,
	WinStreak = true,
	BestWinStreak = true,
	WeaponUses = true,
	EquippedSkin = true,
}

local PlayerStatsService = {}

local pushing: { [Player]: boolean } = {}

local function count(value: any): number
	return math.max(0, math.floor(tonumber(value) or 0))
end

-- Playtime is only banked when the profile is released, so the live session is added on top.
local function lifetimePlaytime(data: any): number
	local seconds = count(data.Playtime)
	local joined = tonumber(data.LastTimeJoined) or 0
	if joined > 0 then
		seconds += math.max(0, os.time() - joined)
	end
	return seconds
end

local function topWeapons(uses: any): { { id: string, name: string, uses: number } }
	local list = {}
	if type(uses) ~= "table" then
		return list
	end
	for id, shots in uses do
		local weapon = WeaponConfig.Weapons[id]
		local amount = count(shots)
		if weapon and amount > 0 then
			table.insert(list, { id = weapon.id, name = weapon.name, uses = amount })
		end
	end
	table.sort(list, function(a, b)
		if a.uses ~= b.uses then
			return a.uses > b.uses
		end
		return a.name < b.name
	end)
	while #list > TOP_WEAPONS do
		table.remove(list)
	end
	return list
end

local function skinName(id: any): string
	for _, skin in SkinConfig.Skins do
		if skin.id == id then
			return skin.name
		end
	end
	return SkinConfig.Default
end

function PlayerStatsService:GetSnapshot(player: Player): { [string]: any }?
	local data = PlayerProfile.Get(player)
	if not data then
		return nil
	end
	local stats = if type(data.Stats) == "table" then data.Stats else {}
	local wins = count(stats.Wins)
	local matches = count(stats.MatchesPlayed)
	local kills = count(stats.Kills)
	local deaths = count(stats.Deaths)
	local damage = count(stats.DamageDealt)
	local fired = count(stats.ShotsFired)
	return {
		name = player.DisplayName,
		userId = player.UserId,
		level = (PlayerLevel.FromXp(count(data.Xp))),
		stats = {
			wins = wins,
			losses = math.max(0, matches - wins),
			winRate = if matches > 0 then math.round(wins / matches * 100) else 0,
			matches = matches,
			damage = damage,
			kills = kills,
			deaths = deaths,
			kd = math.round(kills / math.max(1, deaths) * 10) / 10,
			accuracy = if fired > 0 then math.round(count(stats.ShotsHit) / fired * 100) else 0,
			avgDamage = if matches > 0 then math.round(damage / matches) else 0,
			winStreak = count(data.WinStreak),
			bestWinStreak = count(data.BestWinStreak),
		},
		playtime = lifetimePlaytime(data),
		tank = skinName(data.EquippedSkin),
		topWeapons = topWeapons(data.WeaponUses),
	}
end

function PlayerStatsService:Send(player: Player)
	local snapshot = self:GetSnapshot(player)
	if snapshot then
		PlayerStats:FireClient(player, snapshot)
	end
end

function PlayerStatsService:_pushSoon(player: Player)
	if pushing[player] then
		return
	end
	pushing[player] = true
	task.delay(PUSH_DELAY, function()
		pushing[player] = nil
		if player.Parent then
			self:Send(player)
		end
	end)
end

function PlayerStatsService:_countShot(player: Player, weaponId: string)
	if type(weaponId) ~= "string" or not WeaponConfig.Weapons[weaponId] then
		return
	end
	if not PlayerProfile.IsLoaded(player) then
		return
	end
	local DataManager = Loader.DataManager
	if type(DataManager:GetValue(player, "WeaponUses")) ~= "table" then
		DataManager:SetValue(player, "WeaponUses", {})
	end
	local path = "WeaponUses." .. weaponId
	DataManager:SetValue(player, path, count(DataManager:GetValue(player, path)) + 1)
end

function PlayerStatsService:_publishMatches(player: Player)
	player:SetAttribute(MATCHES_ATTRIBUTE, count(Loader.DataManager:GetValue(player, MATCHES_PATH)))
end

function PlayerStatsService:Init() end

function PlayerStatsService:Start()
	PacketGuard.connect(RequestPlayerStats, "RequestPlayerStats", REQUEST_GAP, function(player)
		self:Send(player)
	end)
	GameEvents.ShotFired:Connect(function(player: Player, weaponId: string)
		self:_countShot(player, weaponId)
	end)
	Loader.DataManager.Changed:Connect(function(player: Player, path: string)
		if PUSH_ROOTS[string.match(path, "^[^%.]+") or path] then
			self:_pushSoon(player)
		end
		if path == MATCHES_PATH or path == "Stats" then
			self:_publishMatches(player)
		end
	end)
	PlayerProfile.OnLoaded(function(player: Player)
		self:_publishMatches(player)
		self:_pushSoon(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		pushing[player] = nil
	end)
end

return PlayerStatsService
