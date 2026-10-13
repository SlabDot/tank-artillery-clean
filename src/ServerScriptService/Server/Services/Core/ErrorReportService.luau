--!strict
local ScriptContext = game:GetService("ScriptContext")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")

local ClientError = Packet("ClientError")

local MAX_ENTRIES = 100
local MAX_MESSAGE = 400
local MAX_TRACE = 1000
-- A client may report a short burst of errors, then about one every two seconds; a looping error is reported once
-- per message by the client anyway.
local REPORT_BURST = 5
local REPORT_REFILL = 0.5
local SUMMARY_LINES = 15

export type Entry = {
	side: string,
	message: string,
	trace: string,
	count: number,
	firstAt: number,
	lastAt: number,
	players: { [string]: boolean },
}

-- Every script error on this server and on its players' clients, de-duplicated with a count, so a bug that only
-- shows on phones or in a live server is still seen: admins read it with /errors (CommandService). The first sighting
-- of each error is logged here too; Roblox's own Error Report keeps the history across servers.
local ErrorReportService = {}

local log = Log.new("ErrorReport")
local entries: { [string]: Entry } = {}
local entryCount = 0

local function clip(text: any, limit: number): string
	local value = if type(text) == "string" then text else ""
	return if #value > limit then string.sub(value, 1, limit) .. "…" else value
end

local function evictOldest()
	local oldestKey, oldestAt = nil, math.huge
	for key, entry in entries do
		if entry.lastAt < oldestAt then
			oldestKey, oldestAt = key, entry.lastAt
		end
	end
	if oldestKey then
		entries[oldestKey] = nil
		entryCount -= 1
	end
end

local function record(side: string, message: string, trace: string, playerName: string?)
	local firstLine = string.match(trace, "[^\n]+") or ""
	local key = `{side}|{message}|{firstLine}`
	local now = os.time()
	local entry = entries[key]
	if not entry then
		if entryCount >= MAX_ENTRIES then
			evictOldest()
		end
		entry = { side = side, message = message, trace = trace, count = 0, firstAt = now, lastAt = now, players = {} }
		entries[key] = entry
		entryCount += 1
		log:Error("%s error%s: %s\n%s", side, if playerName then ` ({playerName})` else "", message, trace)
	end
	entry.count += 1
	entry.lastAt = now
	if playerName then
		entry.players[playerName] = true
	end
end

function ErrorReportService:Record(side: string, message: string, trace: string, playerName: string?)
	record(side, message, trace, playerName)
end

-- The most frequent errors first, one line each.
function ErrorReportService:Summary(): { string }
	local list: { Entry } = {}
	for _, entry in entries do
		table.insert(list, entry)
	end
	table.sort(list, function(a, b)
		return a.count > b.count
	end)
	local lines = {}
	for index = 1, math.min(#list, SUMMARY_LINES) do
		local entry = list[index]
		local players = 0
		for _ in entry.players do
			players += 1
		end
		local who = if players > 0 then `, {players} player(s)` else ""
		local where = string.match(entry.trace, "[^\n]+") or "?"
		table.insert(lines, `{entry.count}x [{entry.side}{who}] {entry.message} @ {where}`)
	end
	return lines
end

function ErrorReportService:Counts(): (number, number)
	local server, client = 0, 0
	for _, entry in entries do
		if entry.side == "server" then
			server += 1
		else
			client += 1
		end
	end
	return server, client
end

function ErrorReportService:Clear()
	table.clear(entries)
	entryCount = 0
end

function ErrorReportService:Init() end

function ErrorReportService:Start()
	ScriptContext.Error:Connect(function(message: string, trace: string)
		record("server", clip(message, MAX_MESSAGE), clip(trace, MAX_TRACE), nil)
	end)
	Log.SetErrorHook(function(line: string)
		-- This service logs each new error itself; collecting that line too would feed back forever.
		if string.find(line, "^%[ErrorReport%]") then
			return
		end
		record("server", clip(line, MAX_MESSAGE), clip(debug.traceback("", 3), MAX_TRACE), nil)
	end)
	ClientError.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or not PacketGuard.burst(player, "ClientError", REPORT_BURST, REPORT_REFILL) then
			return
		end
		local message = clip(data.message, MAX_MESSAGE)
		if message == "" then
			return
		end
		record("client", message, clip(data.trace, MAX_TRACE), player.Name)
	end)
end

return ErrorReportService
