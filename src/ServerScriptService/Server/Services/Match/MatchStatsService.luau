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
-- A bot's ping sits somewhere in this range and wanders a little, as a real connection's does.
local BOT_PING_MIN = 35
local BOT_PING_MAX = 140
local BOT_PING_WANDER = 12

type Row = {
	userId: number,
	name: string,
	team: number,
	damage: number,
	kills: number,
	deaths: number,
	assists: number,
	ping: number,
	-- A bot's outfit, for its avatar; nil for players, whose headshot comes from their account.
	look: any?,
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
			look = row.look,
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

-- Every tank in the round gets a row, bots included, so the scoreboard lists everyone who is playing.
local function open()
	table.clear(rows)
	table.clear(order)
	for _, tank in Loader.ArenaService:Tanks() do
		rows[tank.userId] = {
			userId = tank.userId,
			name = tank.name,
			team = tank.team,
			damage = 0,
			kills = 0,
			deaths = 0,
			assists = 0,
			ping = if tank.player then 0 else math.random(BOT_PING_MIN, BOT_PING_MAX),
			look = tank.look,
			damagedBy = {},
		}
		table.insert(order, tank.userId)
	end
	broadcast()
end

-- `attackerId` is nil for self and teammate hits, which count toward nobody.
local function onHit(victimId: number, attackerId: number?, amount: number, killed: boolean)
	local victimRow = rows[victimId]
	local attackerRow = if attackerId then rows[attackerId] else nil
	if attackerRow and attackerId then
		attackerRow.damage += amount
		if victimRow then
			victimRow.damagedBy[attackerId] = true
		end
	end
	if killed and victimRow then
		victimRow.deaths += 1
		if attackerRow then
			attackerRow.kills += 1
		end
		for userId in victimRow.damagedBy do
			local helper = rows[userId]
			if helper and helper ~= attackerRow then
				helper.assists += 1
			end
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
		local row = rows[userId]
		local player = Players:GetPlayerByUserId(userId)
		if player then
			row.ping = math.floor(player:GetNetworkPing() * 1000 + 0.5)
		elseif userId < 0 then
			local drift = math.random(-BOT_PING_WANDER, BOT_PING_WANDER)
			row.ping = math.clamp(row.ping + drift, BOT_PING_MIN, BOT_PING_MAX)
		end
	end
	broadcast()
end

function MatchStatsService:Init() end

function MatchStatsService:Start()
	GameEvents.RoundStarted:Connect(open)
	GameEvents.TankHit:Connect(onHit)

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
