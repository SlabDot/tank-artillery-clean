--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local Arsenal = require("@game/ServerScriptService/Modules/Weapons/Arsenal")
local CollectionConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/CollectionConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local CollectionState = Packet("CollectionState")
local ClaimCollection = Packet("ClaimCollection")
local Notify = Packet("Notify")

local CLAIM_GAP = 0.4
-- There is no request packet, so the join-time push is repeated in case it lands before the client listens.
local RESEND_DELAYS = { 3, 10 }

local CollectionRewardService = {}

local log = Log.new("CollectionRewardService")
local lastClaim: { [Player]: number } = {}

local function owned(player: Player, kind: string, items: { any }): number
	local total = 0
	for _, item in items do
		if Loader.CosmeticService:Owns(player, kind :: any, item.id) then
			total += 1
		end
	end
	return total
end

-- How many of each thing counts toward the collection, keyed like CollectionConfig.Points.
function CollectionRewardService:Counts(player: Player): { [string]: number }
	local Upgrades = Loader.WeaponUpgradeService
	local counts = {
		Weapon = #Arsenal.ForPlayer(player),
		WeaponLevel = 0,
		WeaponStar = 0,
		Skin = owned(player, "Skin", SkinConfig.Skins),
		Explosion = owned(player, "Explosion", ExplosionConfig.Explosions),
	}
	for _, level in Upgrades:Levels(player) do
		counts.WeaponLevel += level - 1
	end
	for _, stars in Loader.WeaponMasteryService:AllStars(player) do
		counts.WeaponStar += stars
	end
	return counts
end

function CollectionRewardService:Points(player: Player): number
	local total = 0
	for key, amount in self:Counts(player) do
		total += amount * ((CollectionConfig.Points :: any)[key] or 0)
	end
	return total
end

function CollectionRewardService:Claimed(player: Player): number
	local value = Loader.DataManager:GetValue(player, "CollectionClaimed")
	return if type(value) == "number" and value == value then math.max(1, math.floor(value)) else 1
end

function CollectionRewardService:Send(player: Player)
	if not PlayerProfile.IsLoaded(player) then
		return
	end
	local points = self:Points(player)
	CollectionState:FireClient(player, {
		points = points,
		level = CollectionConfig.Level(points),
		claimed = self:Claimed(player),
		counts = self:Counts(player),
	})
end

-- Pays every collection level the player has reached and not claimed yet, in order.
function CollectionRewardService:_claim(player: Player): string?
	local claimed: number = self:Claimed(player)
	local level = CollectionConfig.Level(self:Points(player))
	if level <= claimed then
		return "Collect more to reach the next level"
	end
	for nextLevel = claimed + 1, level do
		-- Marked first so a failed grant can never be claimed twice; Grant never yields.
		if Loader.DataManager:SetValue(player, "CollectionClaimed", nextLevel) == nil then
			return "Try again"
		end
		local grants = CollectionConfig.RewardFor(nextLevel)
		local paid = Loader.InventoryService:Grant(player, grants, `Collection:{nextLevel}`)
		if not paid or #paid < #grants then
			log:Error(
				"collection level %d paid %s of %d grants; the rest is lost",
				nextLevel,
				tostring(paid and #paid),
				#grants
			)
		end
	end
	Loader.InventoryService:SendInventory(player)
	return nil
end

function CollectionRewardService:Init() end

function CollectionRewardService:Start()
	local function refresh(player: Player)
		if player.Parent then
			self:Send(player)
		end
	end
	GameEvents.CollectionChanged:Connect(refresh)
	GameEvents.WeaponUpgraded:Connect(refresh)
	GameEvents.WeaponAscended:Connect(refresh)
	GameEvents.AccountLevelUp:Connect(refresh)
	GameEvents.ShopPurchase:Connect(refresh)
	PlayerProfile.OnLoaded(function(player: Player)
		refresh(player)
		for _, delay in RESEND_DELAYS do
			task.delay(delay, refresh, player)
		end
	end)
	ClaimCollection.OnServerEvent:Connect(function(player: Player)
		local now = os.clock()
		if now - (lastClaim[player] or 0) < CLAIM_GAP or not PlayerProfile.IsLoaded(player) then
			return
		end
		lastClaim[player] = now
		local reason = self:_claim(player)
		self:Send(player)
		if reason then
			Notify:FireClient(player, { text = reason, kind = "error" })
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastClaim[player] = nil
	end)
end

return CollectionRewardService
