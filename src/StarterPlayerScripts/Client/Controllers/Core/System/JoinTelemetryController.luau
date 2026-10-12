--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local ClientReady = require(ReplicatedStorage.Shared.Util.Core.ClientReady)

local JoinTelemetryPacket = Packet("JoinTelemetry")

local player = Players.LocalPlayer

local JoinTelemetryController = {}

function JoinTelemetryController:Init() end

-- How long the join FELT is the one join-funnel number the server can't measure itself.
function JoinTelemetryController:Start()
	task.spawn(function()
		-- Generous cap: past it the reveal never happened (failed load → kick, or
		-- something is deeply wrong) — no telemetry to send either way.
		if not ClientReady.WaitForLoadingDone(150) then return end
		local secs = tonumber(player:GetAttribute("LoadingRevealSeconds")) or time()
		pcall(function()
			JoinTelemetryPacket:Fire({ revealSeconds = secs })
		end)
	end)
end

return JoinTelemetryController
