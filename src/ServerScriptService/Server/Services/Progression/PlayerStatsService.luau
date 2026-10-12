--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.Data.PlayerLevel)
local SkinConfig = require(ReplicatedStorage.Shared.Config.Cosmetics.SkinConfig)
local PacketGuard = require(ServerScriptService.Modules.Core.PacketGuard)
local PlayerProfile = require(ServerScriptService.Modules.Core.PlayerProfile)

local PlayerStats = Packet("PlayerStats")
local RequestPlayerStats = Packet("RequestPlayerStats")

local REQUEST_GAP = 1
local TOP_WEAPONS = 5

local PlayerStatsService = {}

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

function PlayerStatsService:Init() end

function PlayerStatsService:Start()
	PacketGuard.connect(RequestPlayerStats, "RequestPlayerStats", REQUEST_GAP, function(player)
		self:Send(player)
	end)
	GameEvents.ShotFired:Connect(function(player: Player, weaponId: string)
		self:_countShot(player, weaponId)
	end)
end

return PlayerStatsService
