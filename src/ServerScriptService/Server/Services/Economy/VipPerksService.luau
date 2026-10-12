--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))

local VIP_ATTR = "VipPerksActive"
local VIP_KEY = "VIP"

local VipPerksService = {}

local DataManager: any
local MonetizationService: any

local function ownsVip(player: Player): boolean
	MonetizationService = MonetizationService or Loader.MonetizationService
	if MonetizationService and typeof(MonetizationService.OwnsGamepass) == "function" then
		local ok, owns = pcall(function()
			return MonetizationService:OwnsGamepass(player, VIP_KEY)
		end)
		if ok and owns == true then
			return true
		end
	end

	-- MonetizationService answers false until its own Marketplace check finishes, which is after this runs on join,
	-- so the saved pass (only ever written true) has to count too.
	DataManager = DataManager or Loader.DataManager
	if DataManager then
		local passes = DataManager:GetValue(player, "GamePasses")
		if type(passes) == "table" and passes[VIP_KEY] == true then
			return true
		end
	end
	return false
end

function VipPerksService:IsVip(player: Player): boolean
	return player ~= nil and player:GetAttribute(VIP_ATTR) == true
end

function VipPerksService:Refresh(player: Player)
	if not player or not player.Parent then return end
	player:SetAttribute(VIP_ATTR, ownsVip(player))
end

function VipPerksService:_bootstrap(player: Player)
	task.spawn(function()
		local t = 0
		while player.Parent and not player:GetAttribute("DataLoaded") and t < 30 do
			task.wait(0.1)
			t += 0.1
		end
		if not player.Parent then return end
		self:Refresh(player)
	end)
end

function VipPerksService:Init()
	DataManager = Loader.DataManager
end

function VipPerksService:Start()
	DataManager = DataManager or Loader.DataManager
	MonetizationService = Loader.MonetizationService

	Players.PlayerAdded:Connect(function(player)
		self:_bootstrap(player)
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		self:_bootstrap(player)
	end

	if DataManager and DataManager.Changed then
		pcall(function()
			DataManager.Changed:Connect(function(player, path)
				if typeof(path) == "string" and path:find("GamePasses") then
					self:Refresh(player)
				end
			end)
		end)
	end
end

return VipPerksService
