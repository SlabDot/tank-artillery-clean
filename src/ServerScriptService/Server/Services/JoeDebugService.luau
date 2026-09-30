--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local ControllerRegistry = require(ServerStorage.Modules.JoeAI.ControllerRegistry)
local JoeAIConfig = require(ServerStorage.Modules.JoeAI.Config)
local Overlay = require(ServerStorage.Modules.JoeAI.Overlay)

local JoeDebug = Packet("JoeDebug")

local LIVE_ROUND_NOTICE = "Hidden while you are alive in a live round"

local JoeDebugService = {}

local log = Log.new("JoeDebugService")
local viewers: { [Player]: boolean } = {}
local controller: any = nil

-- In a live server the overlay is a wallhack, so an admin only sees it while not playing.
local function mayView(player: Player): boolean
	return RunService:IsStudio() or not Loader.RoundService:IsInRound(player)
end

local function collect(): { [string]: any }?
	local current = controller
	if not current or current.destroyed then
		return { enabled = true, notice = "No Joe controller is running" }
	end
	local ok, frame = pcall(Overlay.Collect, current)
	if not ok then
		log:Warn("overlay collect failed: %s", tostring(frame))
		return nil
	end
	return frame
end

local function broadcast()
	if next(viewers) == nil then
		return
	end
	local frame = collect()
	if not frame then
		return
	end
	for viewer in viewers do
		if mayView(viewer) then
			JoeDebug:FireClient(viewer, frame)
		else
			JoeDebug:FireClient(viewer, { enabled = true, notice = LIVE_ROUND_NOTICE })
		end
	end
end

function JoeDebugService:IsViewing(player: Player): boolean
	return viewers[player] == true
end

function JoeDebugService:SetEnabled(player: Player, enabled: boolean): boolean
	if enabled and not Loader.CommandService:IsAdmin(player) then
		return false
	end
	if enabled then
		viewers[player] = true
	else
		viewers[player] = nil
		JoeDebug:FireClient(player, { enabled = false })
	end
	return true
end

function JoeDebugService:Init() end

function JoeDebugService:Start()
	Overlay.Start()
	ControllerRegistry.Observe(function(_model: Model, bound: any)
		controller = bound
	end)

	local function autoEnable(player: Player)
		if GameConfig.Debug.JoeAI and Loader.CommandService:IsAdmin(player) then
			self:SetEnabled(player, true)
		end
	end
	Players.PlayerAdded:Connect(autoEnable)
	for _, player in Players:GetPlayers() do
		autoEnable(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		viewers[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(JoeAIConfig.OverlayTickSeconds)
			broadcast()
		end
	end)
end

return JoeDebugService
