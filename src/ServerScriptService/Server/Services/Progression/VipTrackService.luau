--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PremiumShopConfig = require(ReplicatedStorage.Shared.Config.Economy.PremiumShopConfig)
local VipTrackConfig = require(ReplicatedStorage.Shared.Config.Progression.VipTrackConfig)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.Data.PlayerLevel)
local RandomItemPolicy = require(ServerScriptService.Modules.Economy.RandomItemPolicy)

local ClaimVipReward = Packet("ClaimVipReward")
local ClaimAllVipRewards = Packet("ClaimAllVipRewards")

local CLAIMED_KEY = "ClaimedVipRewards"
local ALL_GAP = 1

-- The gold VIP row on the level road (VipTrackConfig): a VIP owner claims each reached level's reward once.
local VipTrackService = {}

local lastAll: { [Player]: number } = {}

local function isVip(player: Player): boolean
	local perks = Loader.VipPerksService
	return perks ~= nil and perks:IsVip(player)
end

local function reached(player: Player): number
	return (PlayerLevel.FromXp(tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0))
end

-- A skin, weapon or effect already owned pays its DuplicateMedals instead; everything else goes through
-- InventoryService.
local function grant(player: Player, reward: VipTrackConfig.Reward, source: string): boolean
	local inventory = Loader.InventoryService
	local id = reward.id
	if reward.kind == "Skin" and id then
		local duplicate = if PremiumShopConfig.SkinProducts[id]
			then VipTrackConfig.DuplicateMedals.PaidSkin
			else VipTrackConfig.DuplicateMedals.Skin
		return inventory:GrantCosmetic(player, "Skin", id) or inventory:AddMedals(player, duplicate, `{source}:Duplicate`)
	elseif reward.kind == "Weapon" and id then
		return inventory:GrantWeapon(player, id)
			or inventory:AddMedals(player, VipTrackConfig.DuplicateMedals.Weapon, `{source}:Duplicate`)
	elseif reward.kind == "Explosion" and id then
		local duplicate = if PremiumShopConfig.ExplosionProducts[id]
			then VipTrackConfig.DuplicateMedals.PaidExplosion
			else VipTrackConfig.DuplicateMedals.Explosion
		return inventory:GrantCosmetic(player, "Explosion", id)
			or inventory:AddMedals(player, duplicate, `{source}:Duplicate`)
	end
	return inventory:Grant(player, VipTrackConfig.Grants(reward), source) ~= nil
end

-- Pays one reached level's VIP reward once; false when not VIP, not reached, or already paid.
local function claim(player: Player, level: number): boolean
	local data = Loader.DataManager
	local claimed = data:GetValue(player, CLAIMED_KEY)
	if player:GetAttribute("DataLoaded") ~= true or not isVip(player) or type(claimed) ~= "table" then
		return false
	end
	local reward = VipTrackConfig.RewardAt(level, RandomItemPolicy.IsAllowed(player))
	if not reward or claimed[tostring(level)] or level > reached(player) then
		return false
	end
	-- Marked before granting, so a second request racing this one can never pay twice.
	data:SetValue(player, `{CLAIMED_KEY}.{level}`, true)
	if not grant(player, reward, `Vip:{level}`) then
		data:SetValue(player, `{CLAIMED_KEY}.{level}`, nil)
		return false
	end
	return true
end

function VipTrackService:Init() end

function VipTrackService:Start()
	ClaimVipReward.OnServerEvent:Connect(function(player: Player, data: any)
		local level = if type(data) == "table" then tonumber(data.level) else nil
		if not level or level ~= math.floor(level) then
			return
		end
		-- No toast: the reveal and the coins flying to the counter already show the claim.
		claim(player, level)
	end)
	ClaimAllVipRewards.OnServerEvent:Connect(function(player: Player)
		local now = os.clock()
		if now - (lastAll[player] or 0) < ALL_GAP then
			return
		end
		lastAll[player] = now
		for level = 1, reached(player) do
			claim(player, level)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastAll[player] = nil
	end)
end

return VipTrackService
