--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)

local MatchStats = Packet("MatchStats")
local RequestMatchStats = Packet("RequestMatchStats")

local PING_SECONDS = 2
local BROADCAST_GAP = 0.25

type Row = {
	userId: number,
	name: string,
	team: number,
	damage: number,
	kills: number,
	deaths: number,
	assists: number,
	ping: number,
	damagedBy: { [number]: boolean },
}

local MatchStatsService = {}

local rows: { [number]: Row } = {}
local order: { number } = {}
local pending = false

local function payload(): { [string]: any }
	local list = {}
	for _, userId in order do
		local row = rows[userId]
		table.insert(list, {
			userId = row.userId,
			name = row.name,
			team = row.team,
			damage = math.floor(row.damage),
			kills = row.kills,
			deaths = row.deaths,
			assists = row.assists,
			ping = row.ping,
		})
	end
	local RoundService = Loader.RoundService
	return { mode = if RoundService then RoundService:GetMode() else "FFA", rows = list }
end

local function broadcast()
	if pending then
		return
	end
	pending = true
	task.delay(BROADCAST_GAP, function()
		pending = false
		MatchStats:Fire(payload())
	end)
end

local function open(players: { Player })
	table.clear(rows)
	table.clear(order)
	local RoundService = Loader.RoundService
	for _, player in players do
		rows[player.UserId] = {
			userId = player.UserId,
			name = player.DisplayName,
			team = if RoundService then RoundService:GetTeam(player) else 0,
			damage = 0,
			kills = 0,
			deaths = 0,
			assists = 0,
			ping = 0,
			damagedBy = {},
		}
		table.insert(order, player.UserId)
	end
	broadcast()
end

local function onDamaged(victim: Player, attacker: Player?, amount: number)
	if not attacker or attacker == victim then
		return
	end
	local RoundService = Loader.RoundService
	if RoundService and RoundService:AreTeammates(attacker, victim) then
		return
	end
	local row, victimRow = rows[attacker.UserId], rows[victim.UserId]
	if row then
		row.damage += amount
	end
	if victimRow then
		victimRow.damagedBy[attacker.UserId] = true
	end
	broadcast()
end

local function onDestroyed(victim: Player, killer: Player?)
	local victimRow = rows[victim.UserId]
	if not victimRow then
		return
	end
	victimRow.deaths += 1
	local killerRow = if killer then rows[killer.UserId] else nil
	if killerRow then
		killerRow.kills += 1
	end
	for userId in victimRow.damagedBy do
		local helper = rows[userId]
		if helper and helper ~= killerRow then
			helper.assists += 1
		end
	end
	broadcast()
end

local function refreshPing()
	local RoundService = Loader.RoundService
	if not RoundService or RoundService:GetPhase() == "Lobby" or #order == 0 then
		return
	end
	for _, userId in order do
		local player = Players:GetPlayerByUserId(userId)
		if player then
			rows[userId].ping = math.floor(player:GetNetworkPing() * 1000 + 0.5)
		end
	end
	broadcast()
end

function MatchStatsService:Init() end

function MatchStatsService:Start()
	GameEvents.RoundStarted:Connect(function(_matchId: number, players: { Player })
		open(players)
	end)
	GameEvents.TankDamaged:Connect(onDamaged)
	GameEvents.TankDestroyed:Connect(onDestroyed)

	PacketGuard.connect(RequestMatchStats, "RequestMatchStats", 1, function(player)
		MatchStats:FireClient(player, payload())
	end)

	task.spawn(function()
		while true do
			task.wait(PING_SECONDS)
			refreshPing()
		end
	end)
end

return MatchStatsService
