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

function StudioTestService:NeverDropIdle(): boolean
	return RunService:IsStudio() and StudioConfig.NeverDropIdle
end

function StudioTestService:Init() end

function StudioTestService:Start()
	if not RunService:IsStudio() then
		return
	end
	task.spawn(function()
		while true do
			task.wait(StudioConfig.CheckSeconds)
			if enabled() then
				tryStart()
			end
		end
	end)
end

return StudioTestService
