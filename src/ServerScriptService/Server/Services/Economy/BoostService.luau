--!strict

local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local BoostConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/BoostConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local BOOST_NAMES = { "CurrencyBoost", "XPBoost" }

local log = Log.new("BoostService")

local BoostService = {}

function BoostService:_dm()
	self.DataManager = self.DataManager or Loader.DataManager
	return self.DataManager
end

function BoostService:GetTier(player: Player, boostName: string): number
	local dm = self:_dm()
	local v = dm and dm:GetValue(player, "Boosts." .. boostName)
	if typeof(v) ~= "number" or v < 0 then return 0 end
	return math.floor(v)
end

function BoostService:GetMultiplier(player: Player, boostName: string): number
	return BoostConfig.MultiplierFor(boostName, self:GetTier(player, boostName))
end

-- Mirrored onto attributes so the client can show the active boost without a round-trip.
function BoostService:_syncAttributes(player: Player)
	for _, boostName in BOOST_NAMES do
		player:SetAttribute(boostName, self:GetMultiplier(player, boostName))
	end
end

function BoostService:GetNextTier(player: Player, boostName: string): (number?, BoostConfig.Tier?)
	return BoostConfig.GetNextTier(boostName, self:GetTier(player, boostName))
end

-- Never lowers the tier, so a re-delivered receipt is harmless.
function BoostService:ApplyTier(player: Player, boostName: string, tierIndex: number): boolean
	if typeof(tierIndex) ~= "number" then return false end
	if not BoostConfig.Tiers(boostName)[tierIndex] then return false end
	local dm = self:_dm()
	if not dm then return false end
	if tierIndex <= self:GetTier(player, boostName) then return false end
	if dm:SetValue(player, "Boosts." .. boostName, tierIndex) == nil then
		log:Error("saving %s tier %d for %s (%d) failed", boostName, tierIndex, player.Name, player.UserId)
		return false
	end
	self:_syncAttributes(player)
	return true
end

function BoostService:GrantByProductId(player: Player, productId: number): boolean
	if typeof(productId) ~= "number" then return false end
	local boostName, tierIndex = BoostConfig.FindByProductId(productId)
	if not boostName or not tierIndex then
		log:Error("product %d for %s (%d) is not a boost tier", productId, player.Name, player.UserId)
		return false
	end
	-- Only the next tier is sold; a client can prompt any tier's product itself, so anything else is refunded.
	if tierIndex == self:GetTier(player, boostName) + 1 and self:ApplyTier(player, boostName, tierIndex) then
		return true
	end
	local tier = BoostConfig.Tiers(boostName)[tierIndex]
	local medals = if tier then tier.Price else 0
	log:Warn("%s bought %s tier %d out of order; refunding %d Medals", player.Name, boostName, tierIndex, medals)
	if medals <= 0 or Loader.InventoryService:AddMedals(player, medals, "RobuxRefund:Boost") then
		return true
	end
	log:Error(
		"refunding %d Medals to %s (%d) for %s tier %d failed",
		medals,
		player.Name,
		player.UserId,
		boostName,
		tierIndex
	)
	return false
end

function BoostService:Init()
	self.DataManager = Loader.DataManager
end

local function syncSoon(self, player: Player)
	task.spawn(function()
		for _ = 1, 100 do
			if player.Parent == nil then return end
			if player:GetAttribute("DataLoaded") then
				self:_syncAttributes(player)
				return
			end
			task.wait(0.1)
		end
	end)
end

function BoostService:Start()
	Players.PlayerAdded:Connect(function(p) syncSoon(self, p) end)
	for _, p in ipairs(Players:GetPlayers()) do syncSoon(self, p) end
end

return BoostService
