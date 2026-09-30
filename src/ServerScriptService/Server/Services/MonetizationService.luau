--!strict
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PremiumConfig = require(ReplicatedStorage.Shared.Config.PremiumShopConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)

local FAKE_PURCHASES = (GameConfig.Monetization and GameConfig.Monetization.FakePurchases) == true

local MonetizationService = {}
MonetizationService._owns = {} :: { [number]: { [string]: boolean } }

local productIdToKey: { [number]: string } = {}
local productIdToItem: { [number]: string } = {}

local PromptProductPacket
local PromptGamepassPacket
local NotifyPacket

local function notify(player: Player, text: string, kind: string?)
	if NotifyPacket then NotifyPacket:FireClient(player, { text = text, kind = kind }) end
end

-- Only ever writes true: gamepasses can't be revoked.
function MonetizationService:_persistPass(player: Player, dataKey: string?)
	if not dataKey then return end
	local DataManager = self.DataManager or Loader.DataManager
	if not DataManager then return end
	local passes = DataManager:GetValue(player, "GamePasses")
	if type(passes) ~= "table" then passes = {} end
	if passes[dataKey] == true then return end
	passes[dataKey] = true
	DataManager:SetValue(player, "GamePasses", passes)
end

function MonetizationService:_refresh(player: Player)
	if not player then return end
	local owned = {}
	-- With fake purchases, ownership comes only from the profile, so an admin /reset really
	-- clears passes instead of snapping back to the tester's real Marketplace ownership.
	if FAKE_PURCHASES then
		if not player:GetAttribute("DataLoaded") then
			local t = 0
			while player.Parent and not player:GetAttribute("DataLoaded") and t < 15 do
				task.wait(0.1); t += 0.1
			end
			if not player.Parent then return end
		end
		local DataManager = self.DataManager or Loader.DataManager
		local passes = DataManager and DataManager:GetValue(player, "GamePasses")
		if type(passes) ~= "table" then passes = {} end
		for passKey, pass in pairs(PremiumConfig.GamePasses) do
			owned[passKey] = passes[pass.DataKey] == true
		end
		self._owns[player.UserId] = owned
		return
	end
	for passKey, pass in pairs(PremiumConfig.GamePasses) do
		if pass.Id and pass.Id > 0 then
			local ok, result = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.Id)
			end)
			owned[passKey] = (ok and result) == true
		else
			owned[passKey] = false
		end
		if owned[passKey] then self:_persistPass(player, pass.DataKey) end
	end
	self._owns[player.UserId] = owned
end

function MonetizationService:OwnsGamepass(player: Player, key: string): boolean
	if not player then return false end
	local owned = self._owns[player.UserId]
	return owned ~= nil and owned[key] == true
end

function MonetizationService:GetGamepassCurrencyMult(player: Player): number
	local mult = 1
	if not player then return mult end
	local owned = self._owns[player.UserId]
	if not owned then return mult end
	for passKey, pass in pairs(PremiumConfig.GamePasses) do
		if owned[passKey] and pass.CurrencyMultiplier then mult *= pass.CurrencyMultiplier end
	end
	return mult
end

function MonetizationService:_grantProduct(player: Player, key: string): boolean
	local product = PremiumConfig.Products[key]
	if not product then return false end
	local amount = product.Grant and tonumber(product.Grant.Currency)
	if not amount or amount <= 0 then return true end
	local CurrencyService = self.CurrencyService or Loader.CurrencyService
	if not CurrencyService then return false end
	CurrencyService:Grant(player, "Currency", amount, "RobuxPack:" .. tostring(key))
	-- Its own sku so bought currency is never summed with earned currency when tuning.
	local Analytics = Loader.AnalyticsService
	if Analytics then
		pcall(function() Analytics:LogCurrencySource(player, amount, "RobuxPack:" .. tostring(key)) end)
	end
	return true
end

function MonetizationService:_grantItem(player: Player, itemId: string): boolean
	return false
end

function MonetizationService:_processReceipt(receiptInfo: any)
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then return Enum.ProductPurchaseDecision.NotProcessedYet end
	local pid = receiptInfo.ProductId
	local granted = false
	local ok, err = pcall(function()
		if productIdToKey[pid] then granted = self:_grantProduct(player, productIdToKey[pid])
		elseif productIdToItem[pid] then granted = self:_grantItem(player, productIdToItem[pid])
		else
			local BoostService = self.BoostService or Loader.BoostService
			if BoostService and typeof(BoostService.GrantByProductId) == "function" then
				granted = BoostService:GrantByProductId(player, pid)
			end
		end
	end)
	if not ok then warn("[MonetizationService] grant error: " .. tostring(err)) return Enum.ProductPurchaseDecision.NotProcessedYet end
	if granted then return Enum.ProductPurchaseDecision.PurchaseGranted end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

-- Kind-tagged shapes are matched before a bare `key`, because a kind-tagged payload can also
-- carry a `key` and would otherwise be misread as a consumable.
function MonetizationService:_resolveProductId(data: any): number
	if type(data) ~= "table" then return 0 end
	if data.kind == "item" and data.id then
		return (PremiumConfig.ItemProducts or {})[data.id] or 0
	end
	if data.key then
		local product = PremiumConfig.Products[data.key]
		return (product and product.Id) or 0
	end
	return 0
end

function MonetizationService:_fakeGrant(player: Player, data: any): boolean
	if type(data) ~= "table" then return false end
	if data.kind == "item" and data.id then return self:_grantItem(player, data.id) end
	if data.key then return self:_grantProduct(player, data.key) end
	return false
end

-- The product depends on the player's current tier, so it can't use _resolveProductId.
function MonetizationService:_onPromptBoost(player: Player, boostName: string)
	local BoostService = self.BoostService or Loader.BoostService
	if not BoostService then notify(player, "Something went wrong.", "error"); return end
	local tierIndex, tier = BoostService:GetNextTier(player, boostName)
	if not tierIndex or not tier then notify(player, "Already maxed out!", "info"); return end
	if FAKE_PURCHASES then
		local applied = BoostService:ApplyTier(player, boostName, tierIndex)
		if applied then
			notify(player, ("%dx boost! (dev free)"):format(tier.Multiplier), "success")
		else
			notify(player, "Already maxed out!", "info")
		end
	elseif tier.DevProductId and tier.DevProductId > 0 then
		local ok, err = pcall(function() MarketplaceService:PromptProductPurchase(player, tier.DevProductId) end)
		if not ok then warn("[MonetizationService] boost prompt failed: " .. tostring(err)) notify(player, "Something went wrong.", "error") end
	else
		notify(player, "Coming soon!", "info")
	end
end

function MonetizationService:_onPromptProduct(player: Player, data: any)
	if type(data) == "table" and data.kind == "boost" and data.boost then
		return self:_onPromptBoost(player, data.boost)
	end
	local productId = self:_resolveProductId(data)
	if productId and productId > 0 then
		local ok, err = pcall(function() MarketplaceService:PromptProductPurchase(player, productId) end)
		if not ok then warn("[MonetizationService] product prompt failed: " .. tostring(err)) notify(player, "Something went wrong.", "error") end
	elseif FAKE_PURCHASES then
		local ok, granted = pcall(function() return self:_fakeGrant(player, data) end)
		if ok and granted then
			notify(player, "Purchased! (dev free)", "success")
		else
			notify(player, "Coming soon!", "info")
		end
	else
		notify(player, "Coming soon!", "info")
	end
end

function MonetizationService:_onPromptGamepass(player: Player, data: any)
	local key = type(data) == "table" and data.key or nil
	local pass = key and PremiumConfig.GamePasses[key]
	local id = (pass and pass.Id) or 0
	-- Checked before the id because Studio cannot complete a real Robux purchase.
	if FAKE_PURCHASES and key and pass then
		local owned = self._owns[player.UserId]
		if not owned then owned = {}; self._owns[player.UserId] = owned end
		owned[key] = true
		self:_persistPass(player, pass.DataKey)
		notify(player, "Unlocked! (dev free)", "success")
		return
	end
	if id > 0 then
		local ok, err = pcall(function() MarketplaceService:PromptGamePassPurchase(player, id) end)
		if not ok then warn("[MonetizationService] gamepass prompt failed: " .. tostring(err)) notify(player, "Something went wrong.", "error") end
	else
		notify(player, "Coming soon!", "info")
	end
end

function MonetizationService:_buildReverseMaps()
	for key, product in pairs(PremiumConfig.Products) do
		if product.Id and product.Id > 0 then productIdToKey[product.Id] = key end
	end
	for itemId, pid in pairs(PremiumConfig.ItemProducts or {}) do
		if pid and pid > 0 then productIdToItem[pid] = itemId end
	end
end

function MonetizationService:Init()
	self.DataManager = Loader.DataManager
	self.CurrencyService = Loader.CurrencyService
	self.BoostService = Loader.BoostService
end

function MonetizationService:Start()
	self:_buildReverseMaps()
	PromptProductPacket = Packet("PromptProduct")
	PromptGamepassPacket = Packet("PromptGamepass")
	NotifyPacket = Packet("Notify")
	MarketplaceService.ProcessReceipt = function(receiptInfo)
		return self:_processReceipt(receiptInfo)
	end
	PromptProductPacket.OnServerEvent:Connect(function(player, data)
		local ok, err = pcall(function() self:_onPromptProduct(player, data) end)
		if not ok then warn("[MonetizationService] PromptProduct error: " .. tostring(err)) end
	end)
	PromptGamepassPacket.OnServerEvent:Connect(function(player, data)
		local ok, err = pcall(function() self:_onPromptGamepass(player, data) end)
		if not ok then warn("[MonetizationService] PromptGamepass error: " .. tostring(err)) end
	end)
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, _gamePassId, wasPurchased)
		if wasPurchased then task.spawn(function() self:_refresh(player) end) end
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function() self:_refresh(player) end)
	end
	Players.PlayerAdded:Connect(function(player)
		task.spawn(function() self:_refresh(player) end)
	end)
	Players.PlayerRemoving:Connect(function(player)
		self._owns[player.UserId] = nil
	end)
end

return MonetizationService
