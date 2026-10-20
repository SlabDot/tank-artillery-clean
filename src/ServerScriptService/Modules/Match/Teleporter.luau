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
		log:Info("TeleportAsync failed (attempt %d of %d): %s; retrying", attempt, GLOBAL.Retries, tostring(err))
		task.wait(GLOBAL.RetrySeconds)
	end
	log:Warn("TeleportAsync gave up after %d attempts; the players stay on this server", GLOBAL.Retries)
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
		log:Info("ReserveServer failed (attempt %d of %d): %s; retrying", attempt, GLOBAL.Retries, tostring(code))
		task.wait(GLOBAL.RetrySeconds)
	end
	log:Warn("ReserveServer gave up after %d attempts; no match server reserved", GLOBAL.Retries)
	return nil, nil
end

return Teleporter
