--!strict
local Players = game:GetService("Players")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")

local JoinTelemetryPacket = Packet("JoinTelemetry")

-- Set by LoadingHandler: the stage it is on, and "Stage=secs ..." for the stages it has finished.
local STAGE_ATTRIBUTE = "LoadingStage"
local STAGE_TIMES_ATTRIBUTE = "LoadingStageTimes"
-- Packet.Any corrupts strings over 255 bytes.
local MAX_STAGE_TIMES = 250

local player = Players.LocalPlayer

local JoinTelemetryController = {}

local function sendStage()
	local stage = player:GetAttribute(STAGE_ATTRIBUTE)
	if type(stage) == "string" then
		pcall(function()
			JoinTelemetryPacket:Fire({ stage = stage })
		end)
	end
end

function JoinTelemetryController:Init() end

-- How long the join FELT is the one join-funnel number the server can't measure itself.
function JoinTelemetryController:Start()
	task.spawn(function()
		-- The server then knows where a player who leaves on the loading screen was stuck.
		sendStage()
		local stageChanged = player:GetAttributeChangedSignal(STAGE_ATTRIBUTE):Connect(sendStage)
		-- Generous cap: past it the reveal never happened (failed load → kick, or
		-- something is deeply wrong) — no telemetry to send either way.
		local done = ClientReady.WaitForLoadingDone(150)
		stageChanged:Disconnect()
		if not done then return end
		local secs = tonumber(player:GetAttribute("LoadingRevealSeconds")) or time()
		local stages = player:GetAttribute(STAGE_TIMES_ATTRIBUTE)
		pcall(function()
			JoinTelemetryPacket:Fire({
				revealSeconds = secs,
				stages = if type(stages) == "string" then string.sub(stages, 1, MAX_STAGE_TIMES) else nil,
			})
		end)
	end)
end

return JoinTelemetryController
