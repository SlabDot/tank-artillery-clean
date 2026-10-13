--!strict
-- Sends players to a reserved match server or back to a public lobby, retrying a failed teleport. Teleport data
-- passes through the client, so it only ever carries requests (which mode to queue again), never anything trusted.
local TeleportService = game:GetService("TeleportService")

local MatchmakingConfig = require("@game/ReplicatedStorage/Shared/Config/Match/MatchmakingConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local GLOBAL = MatchmakingConfig.Global

local Teleporter = {}

local log = Log.new("Teleporter")

local function send(players: { Player }, options: TeleportOptions): boolean
	for attempt = 1, GLOBAL.Retries do
		local present = {}
		for _, player in players do
			if player.Parent then
				table.insert(present, player)
			end
		end
		if #present == 0 then
			return false
		end
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(game.PlaceId, present, options)
		end)
		if ok then
			return true
		end
		warn(`[Teleporter] teleport failed (attempt {attempt}): {err}`)
		task.wait(GLOBAL.RetrySeconds)
	end
	log:Error("teleport gave up after %d attempts", GLOBAL.Retries)
	return false
end

-- `data` rides along to the match server (e.g. analytics funnel attempts).
function Teleporter.ToMatch(players: { Player }, accessCode: string, data: { [string]: any }?): boolean
	local options = Instance.new("TeleportOptions")
	options.ReservedServerAccessCode = accessCode
	if data then
		options:SetTeleportData(data)
	end
	return send(players, options)
end

-- `data` rides along to the lobby (e.g. { again = { mode = "Duel" } } to queue again on arrival).
function Teleporter.ToLobby(players: { Player }, data: { [string]: any }?): boolean
	local options = Instance.new("TeleportOptions")
	if data then
		options:SetTeleportData(data)
	end
	return send(players, options)
end

-- Reserves a fresh match server: its access code and its PrivateServerId (where its roster is filed).
function Teleporter.Reserve(): (string?, string?)
	for attempt = 1, GLOBAL.Retries do
		local ok, code, serverId = pcall(function()
			return TeleportService:ReserveServer(game.PlaceId)
		end)
		if ok and type(code) == "string" and type(serverId) == "string" then
			return code, serverId
		end
		warn(`[Teleporter] reserving a match server failed (attempt {attempt}): {code}`)
		task.wait(GLOBAL.RetrySeconds)
	end
	log:Error("reserving a match server gave up after %d attempts", GLOBAL.Retries)
	return nil, nil
end

return Teleporter
