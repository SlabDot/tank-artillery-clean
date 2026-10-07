--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local StudioConfig = require(ReplicatedStorage.Shared.Config.StudioConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)

local AUTO_ROUND_ATTRIBUTE = "StudioAutoRound"

local StudioTestService = {}

local log = Log.new("StudioTestService")
local queuedOnJoin: { [Player]: boolean } = {}

local function enabled(): boolean
	return RunService:IsStudio() and StudioConfig.AutoRound and Workspace:GetAttribute(AUTO_ROUND_ATTRIBUTE) ~= false
end

local function readyPlayers(): { Player }
	local ready = {}
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("DataLoaded") == true and player.Character then
			table.insert(ready, player)
		end
	end
	return ready
end

local function tryStart()
	local RoundService, MatchmakingService = Loader.RoundService, Loader.MatchmakingService
	if not RoundService or not MatchmakingService or not RoundService:CanStart() then
		return
	end
	local players = readyPlayers()
	if #players == 0 then
		return
	end
	if #players == 1 then
		if MatchmakingService:StartPractice(players[1], StudioConfig.AutoRoundKind) then
			log:Info("auto %s round for %s", StudioConfig.AutoRoundKind, players[1].Name)
		end
		return
	end
	if RoundService:StartRound(players, nil, "FFA") then
		log:Info("auto free-for-all round for %d players", #players)
	end
end

local function queueNewPlayers()
	local MatchmakingService = Loader.MatchmakingService
	for _, player in readyPlayers() do
		if not queuedOnJoin[player] and MatchmakingService:Add(player, nil) then
			queuedOnJoin[player] = true
			log:Info("queued %s on join", player.Name)
		end
	end
end

function StudioTestService:NeverDropIdle(): boolean
	return RunService:IsStudio() and StudioConfig.NeverDropIdle
end

-- Queue and lobby waits are capped in Studio so a playtest reaches a match quickly.
function StudioTestService:CapWait(seconds: number): number
	return if RunService:IsStudio() then math.min(seconds, StudioConfig.QueueSeconds) else seconds
end

-- What a lone queued player gets in Studio when the wait runs out, or nil for the live rule.
function StudioTestService:SoloQueueKind(): string?
	return if RunService:IsStudio() then StudioConfig.SoloQueueKind else nil
end

function StudioTestService:Init() end

function StudioTestService:Start()
	if not RunService:IsStudio() then
		return
	end
	Players.PlayerRemoving:Connect(function(player)
		queuedOnJoin[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(StudioConfig.CheckSeconds)
			if enabled() then
				tryStart()
			elseif StudioConfig.QueueOnJoin then
				queueNewPlayers()
			end
		end
	end)
end

return StudioTestService
