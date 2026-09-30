--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)

local JoeStateChanged = Packet("JoeStateChanged")
local Notify = Packet("Notify")

local PHASE_ATTRIBUTE = "CarPhase"
local CALM_STATES = { roaming = true, idle = true, activity = true }

local JoeTripService = {}

local log = Log.new("JoeTripService")
local tripJanitor = Janitor.new()
local tripsThisRound = 0
local away = false
local tripping = false

local function notifyTeam(text: string, kind: string)
	for _, member in Loader.RoundService:GetPlayers() do
		if member.Parent and Loader.RoundService:IsInRound(member) then
			Notify:FireClient(member, { text = text, kind = kind })
		end
	end
end

local function endTrip()
	tripJanitor:Cleanup()
	if away then
		away = false
		GameEvents.JoeReturned:Fire()
		JoeStateChanged:Fire({ state = "Routine" })
		log:Info("Joe is back from the Power Plant")
	end
	tripping = false
end

function JoeTripService:IsAway(): boolean
	return away
end

function JoeTripService:_onPhase(phase: any, awaySeconds: number)
	if phase == "stage" and not away then
		away = true
		GameEvents.JoeDeparted:Fire(awaySeconds)
		JoeStateChanged:Fire({ state = "Away", awayUntil = TimerKit.Now() + awaySeconds })
		notifyTeam("Joe drove off to the Power Plant. Move!", "success")
	elseif phase == "returning" and away then
		notifyTeam("You hear Joe's car coming back...", "error")
	elseif phase == nil then
		endTrip()
	end
end

function JoeTripService:TryStart(): boolean
	local JoeService = Loader.JoeService
	local controller = JoeService:Controller()
	local rig = JoeService:Model()
	if tripping or not controller or not rig or not CALM_STATES[controller.state] then
		return false
	end

	local awaySeconds = math.random(JoeConfig.Trip.MinAwaySeconds, JoeConfig.Trip.MaxAwaySeconds)
	if not controller:StartTrip(awaySeconds) then
		return false
	end

	tripping = true
	tripsThisRound += 1
	tripJanitor:Add(rig:GetAttributeChangedSignal(PHASE_ATTRIBUTE):Connect(function()
		self:_onPhase(rig:GetAttribute(PHASE_ATTRIBUTE), awaySeconds)
	end), "Disconnect")
	notifyTeam("You hear an engine start in the garage...", "info")
	log:Info("Joe starts a trip, away for %ds", awaySeconds)
	return true
end

function JoeTripService:_roll()
	local RoundService = Loader.RoundService
	if RoundService:GetPhase() ~= "Active" or tripping then
		return
	end
	if tripsThisRound >= JoeConfig.Trip.MaxPerRound then
		return
	end
	local elapsed = RoundConfig.Phases.Active - RoundService:SecondsRemaining()
	if elapsed < JoeConfig.Trip.EarliestSeconds or elapsed > JoeConfig.Trip.LatestSeconds then
		return
	end
	-- The car is in the garage; Joe does not drive off from underneath the house.
	if Loader.JoeService:IsHunting() or Loader.BasementService:JoeInBasement() then
		return
	end
	if math.random() < JoeConfig.Trip.ChancePerCheck then
		self:TryStart()
	end
end

function JoeTripService:Init() end

function JoeTripService:Start()
	GameEvents.RoundStarted:Connect(function()
		endTrip()
		tripsThisRound = 0
	end)
	GameEvents.RoundEnded:Connect(function()
		endTrip()
	end)

	task.spawn(function()
		while true do
			task.wait(JoeConfig.Trip.CheckSeconds)
			local ok, err = pcall(function()
				self:_roll()
			end)
			if not ok then
				log:Error("trip roll failed: %s", tostring(err))
			end
		end
	end)
end

return JoeTripService
