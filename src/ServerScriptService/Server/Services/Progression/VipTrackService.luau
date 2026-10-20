--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local PremiumShopConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/PremiumShopConfig")
local VipTrackConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/VipTrackConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")

local ClaimVipReward = Packet("ClaimVipReward")
local ClaimAllVipRewards = Packet("ClaimAllVipRewards")

local CLAIMED_KEY = "ClaimedVipRewards"
local ALL_GAP = 1

-- The gold VIP row on the level road (VipTrackConfig): a VIP owner claims each reached level's reward once.
local VipTrackService = {}

local log = Log.new("VipTrackService")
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
	local grants = VipTrackConfig.Grants(reward)
	local paid = inventory:Grant(player, grants, source)
	if paid and #paid < #grants then
		log:Error("%s paid %d of %d grants; the rest is lost", source, #paid, #grants)
	end
	return paid ~= nil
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
		log:Error(
			"paying VIP level %d (%s %s) failed; the claim is undone so it can be claimed again",
			level,
			reward.kind,
			tostring(reward.id)
		)
		data:SetValue(player, `{CLAIMED_KEY}.{level}`, nil)
		return false
	end
	return true
end

local REWARD_EXISTS: { [string]: (id: any) -> boolean } = {
	Skin = SkinConfig.Exists,
	Explosion = ExplosionConfig.Exists,
	Weapon = function(id: any): boolean
		return type(id) == "string" and WeaponConfig.Weapons[id] ~= nil
	end,
}

local function checkItem(where: string, id: string?)
	if not id or not CrateConfig.Items[id] then
		log:Error("%s names unknown item %s", where, tostring(id))
	elseif not VipTrackConfig.NoRandomMedals[id] then
		log:Error("%s item %s has no NoRandomMedals: restricted accounts would get 0 Medals", where, id)
	end
end

local function checkTrack()
	for _, id in VipTrackConfig.ItemCycle do
		checkItem("ItemCycle", id)
	end
	for level, milestone in VipTrackConfig.Milestones do
		local where = `Milestone {level}`
		if milestone.kind == "Item" then
			checkItem(where, milestone.id)
		elseif milestone.kind ~= "Medals" then
			local exists = REWARD_EXISTS[milestone.kind]
			if not exists or not exists(milestone.id) then
				log:Error("%s names unknown %s %s", where, milestone.kind, tostring(milestone.id))
			end
		end
	end
end

function VipTrackService:Init() end

function VipTrackService:Start()
	checkTrack()
	ClaimVipReward.OnServerEvent:Connect(function(player: Player, data: any)
		local level = if type(data) == "table" then tonumber(data.level) else nil
		if not level or level ~= math.floor(level) then
			return
		end
		-- No toast: the reveal and the coins flying to the counter already show the claim.
		if not claim(player, level) and player:GetAttribute("DataLoaded") == true and level > reached(player) then
			log:Warn("a client claimed VIP level %d before reaching it; refused", level)
		end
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
