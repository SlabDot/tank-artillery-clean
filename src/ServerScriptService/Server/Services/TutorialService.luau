--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local Steps = require(ReplicatedStorage.Shared.Config.TutorialSteps)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)

local Tutorial = Packet("Tutorial")

local TutorialService = {}

local DataManager: any

local function waitForData(player: Player): boolean
	local t = 0
	while player.Parent and not player:GetAttribute("DataLoaded") and t < 30 do
		task.wait(0.1)
		t += 0.1
	end
	return player.Parent ~= nil
end

function TutorialService:IsTutorialCompleted(player: Player): boolean
	-- The feature's off switch. It never writes the profile, so re-enabling resumes saved progress.
	if GameConfig.TutorialEnabled == false then return true end
	DataManager = DataManager or Loader.DataManager
	if not DataManager then return false end
	return DataManager:GetValue(player, "Tutorial.Completed") == true
end

function TutorialService:_sendStart(player: Player)
	if not player or not player.Parent then return end
	if self:IsTutorialCompleted(player) then return end
	local savedStep = DataManager:GetValue(player, "Tutorial.Step") or 0
	pcall(function()
		Tutorial:FireClient(player, { Type = "Start", SavedStep = savedStep })
	end)
end

function TutorialService:_bootstrap(player: Player)
	task.spawn(function()
		if not waitForData(player) then return end
		local completed = self:IsTutorialCompleted(player)
		player:SetAttribute("TutorialCompleted", completed)
		if completed then return end
		-- Best-effort push; the client also fires { Type = "Request" } once its listener
		-- connects, which is the reliable path.
		self:_sendStart(player)
	end)
end

function TutorialService:CompleteTutorial(player: Player)
	DataManager = DataManager or Loader.DataManager
	if not DataManager then return end
	if self:IsTutorialCompleted(player) then
		player:SetAttribute("TutorialCompleted", true)
		return
	end
	DataManager:SetValue(player, "Tutorial.Completed", true)
	player:SetAttribute("TutorialCompleted", true)

	local Analytics = Loader.AnalyticsService
	if Analytics and typeof(Analytics.LogTutorialCompleted) == "function" then
		pcall(function() Analytics:LogTutorialCompleted(player) end)
	end
end

function TutorialService:ResetForPlayer(player: Player)
	DataManager = DataManager or Loader.DataManager
	if not DataManager then return end
	if GameConfig.TutorialEnabled == false then
		warn("[TutorialService] /resettutorial ignored — GameConfig.TutorialEnabled is false")
		return
	end
	DataManager:SetValue(player, "Tutorial.Completed", false)
	DataManager:SetValue(player, "Tutorial.Step", 0)
	player:SetAttribute("TutorialCompleted", false)
	player:SetAttribute("TutorialActive", false)
	-- The onboarding funnel dedupes against a persisted step, so a replay logs nothing unless reset.
	local Analytics = Loader.AnalyticsService
	if Analytics and typeof(Analytics.ResetFunnel) == "function" then
		pcall(function() Analytics:ResetFunnel(player) end)
	end
	self:_sendStart(player)
end

function TutorialService:Init()
	DataManager = Loader.DataManager
end

function TutorialService:Start()
	DataManager = DataManager or Loader.DataManager

	Tutorial.OnServerEvent:Connect(function(player, data)
		if type(data) ~= "table" then return end
		local t = data.Type

		if t == "Request" then
			task.spawn(function()
				if not waitForData(player) then return end
				self:_sendStart(player)
			end)

		elseif t == "Complete" then
			self:CompleteTutorial(player)

		elseif t == "Step" then
			local step = tonumber(data.Step)
			if not step then return end
			if self:IsTutorialCompleted(player) then return end
			local current = DataManager:GetValue(player, "Tutorial.Step") or 0
			if step > current then
				DataManager:SetValue(player, "Tutorial.Step", step)
				local Analytics = Loader.AnalyticsService
				if Analytics and typeof(Analytics.LogTutorialStep) == "function" then
					pcall(function() Analytics:LogTutorialStep(player, step) end)
				end
				if step >= Steps.Final then
					self:CompleteTutorial(player)
				end
			end
		end
	end)

	Players.PlayerAdded:Connect(function(player)
		self:_bootstrap(player)
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		self:_bootstrap(player)
	end
end

return TutorialService
