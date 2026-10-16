--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")

local MatchStats = Packet("MatchStats")
local RequestMatchStats = Packet("RequestMatchStats")

local PING_SECONDS = 2
local PING_CHANGE_MS = 15
local BROADCAST_GAP = 0.25
-- A bot's ping sits somewhere in this range and wanders a little, as a real connection's does.
local BOT_PING_MIN = 35
local BOT_PING_MAX = 140
local BOT_PING_WANDER = 20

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

-- One match's scoreboard; every match in this server keeps its own.
type Board = {
	matchId: number,
	rows: { [number]: Row },
	order: { number },
	pending: boolean,
}

local MatchStatsService = {}

local boards: { [number]: Board } = {}

local function payload(board: Board?): { [string]: any }
	if not board then
		return { mode = "FFA", rows = {} }
	end
	local list = {}
	for _, userId in board.order do
		local row = board.rows[userId]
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
	return { mode = Loader.RoundService:GetMode(board.matchId), rows = list }
end

local function broadcast(board: Board)
	if board.pending then
		return
	end
	board.pending = true
	task.delay(BROADCAST_GAP, function()
		board.pending = false
		if boards[board.matchId] == board then
			Loader.RoundService:Fire(board.matchId, MatchStats, payload(board))
		end
	end)
end

-- Every tank in the round gets a row, bots included, so the scoreboard lists everyone who is playing.
local function open(matchId: number)
	local board: Board = { matchId = matchId, rows = {}, order = {}, pending = false }
	for _, tank in Loader.ArenaService:Tanks(matchId) do
		board.rows[tank.userId] = {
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
		table.insert(board.order, tank.userId)
	end
	boards[matchId] = board
	broadcast(board)
end

-- Player and bot ids are unique across the server's matches, so the victim's tank names the scoreboard.
local function boardOf(userId: number): Board?
	local tank = Loader.ArenaService:TankById(userId)
	return if tank then boards[tank.matchId] else nil
end

-- `attackerId` is nil for self and teammate hits, which count toward nobody.
local function onHit(victimId: number, attackerId: number?, amount: number, killed: boolean)
	local board = boardOf(victimId)
	if not board then
		return
	end
	local rows = board.rows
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
	broadcast(board)
end

-- The whole board goes to every player in the match, so it is only re-sent when a ping has really moved.
local function refreshPing(board: Board)
	local moved = false
	for _, userId in board.order do
		local row = board.rows[userId]
		local player = Players:GetPlayerByUserId(userId)
		local ping = row.ping
		if player then
			ping = math.floor(player:GetNetworkPing() * 1000 + 0.5)
		elseif userId < 0 then
			local drift = math.random(-BOT_PING_WANDER, BOT_PING_WANDER)
			ping = math.clamp(row.ping + drift, BOT_PING_MIN, BOT_PING_MAX)
		end
		if math.abs(ping - row.ping) >= PING_CHANGE_MS then
			row.ping = ping
			moved = true
		end
	end
	if moved then
		broadcast(board)
	end
end

function MatchStatsService:Init() end

-- Match `matchId`'s board as it stands, to one player who starts seeing it mid-match (a watcher).
function MatchStatsService:SendState(player: Player, matchId: number)
	MatchStats:FireClient(player, payload(boards[matchId]))
end

function MatchStatsService:Start()
	GameEvents.RoundStarted:Connect(open)
	GameEvents.TankHit:Connect(onHit)
	GameEvents.MatchClosed:Connect(function(matchId: number)
		boards[matchId] = nil
	end)

	PacketGuard.connect(RequestMatchStats, "RequestMatchStats", 1, function(player)
		local match = Loader.RoundService:ViewedMatch(player)
		MatchStats:FireClient(player, payload(if match then boards[match.id] else nil))
	end)

	task.spawn(function()
		while true do
			task.wait(PING_SECONDS)
			for _, board in boards do
				refreshPing(board)
			end
		end
	end)
end

return MatchStatsService
