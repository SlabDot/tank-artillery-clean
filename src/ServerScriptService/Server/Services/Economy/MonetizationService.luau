--!strict
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PremiumConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/PremiumShopConfig")
local GameConfig = require("@game/ReplicatedStorage/Shared/Config/Core/GameConfig")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")
local DevProducts = require("@game/ReplicatedStorage/Shared/Config/Economy/DevProducts")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local DraftConfig = require("@game/ReplicatedStorage/Shared/Config/Match/DraftConfig")
local WinStreakConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/WinStreakConfig")
local MatchOffersConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/MatchOffersConfig")
local SupplyDropConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/SupplyDropConfig")
local LobbyPaceConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/LobbyPaceConfig")
local ReceiptLedger = require("@game/ServerScriptService/Modules/Economy/ReceiptLedger")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

type SkinProduct = PremiumConfig.SkinProduct
type MedalBundle = PremiumConfig.MedalBundle

-- Studio only: a live server with the flag left on would hand out everything for free.
local FAKE_PURCHASES = RunService:IsStudio()
	and (GameConfig.Monetization and GameConfig.Monetization.FakePurchases) == true
local PROMPT_GAP = 0.5
-- PendingWeaponUpgrade holds one weapon, so a second upgrade prompt waits until the first one's receipt or cancel:
-- otherwise both could be bought for one level, or the first receipt would upgrade the second weapon. A prompt the
-- player walked away from without either stops blocking after this long.
local UPGRADE_LOCK_SECONDS = 120
-- The match-start roll's Robux buys: which DraftService action each delivers, and the Medals it pays back if the
-- hand has moved on by the time the receipt arrives.
local DRAFT_PRODUCTS: { [string]: { action: string, refund: number } } = {
	DraftReroll = { action = "reroll", refund = DraftConfig.RerollRobux },
	DraftAllWeapons = { action = "all", refund = DraftConfig.AllRobux },
}

-- The Starter Pack is a real limited offer: it starts on the first lobby visit and ends `StarterPack.Remaining`
-- seconds later by the wall clock, online or not, for good. The end time is mirrored to this attribute (0 once it
-- is over or bought) so the client can count down.
local STARTER_KEY = "StarterPack"
local STARTER_ATTRIBUTE = "StarterOfferEndsAt"
-- The clock waits until the player is free in a lobby: past the first match and the lobby guide, not in a match.
-- The guide is set a moment after a join, so that has to hold for STARTER_SETTLE seconds in a row first.
local STARTER_CHECK_SECONDS = 2
local STARTER_SETTLE = 10
-- Sold outright only to accounts that can't open crates; everyone else wins them from the crates.
local DIRECT_KINDS: { [any]: boolean } = { skin = true, weapon = true, explosion = true }

local log = Log.new("MonetizationService")

local MonetizationService = {}
MonetizationService._owns = {} :: { [number]: { [string]: boolean } }

local productIdToKey: { [number]: string } = {}
local productIdToItem: { [number]: string } = {}
local productIdToEconomyKey: { [number]: string } = {}
local upgradePromptAt: { [Player]: number } = {}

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
	if not player:GetAttribute("DataLoaded") then
		local t = 0
		while player.Parent and not player:GetAttribute("DataLoaded") and t < 15 do
			task.wait(0.1); t += 0.1
		end
		if not player.Parent then return end
	end
	-- With fake purchases, ownership comes only from the profile, so an admin /reset really
	-- clears passes instead of snapping back to the tester's real Marketplace ownership.
	if FAKE_PURCHASES then
		local DataManager = self.DataManager or Loader.DataManager
		local passes = DataManager and DataManager:GetValue(player, "GamePasses")
		if type(passes) ~= "table" then passes = {} end
		for passKey, pass in pairs(PremiumConfig.GamePasses) do
			owned[passKey] = passes[pass.DataKey] == true
		end
		self._owns[player.UserId] = owned
		self:_grantPassRewards(player)
		return
	end
	local DataManager = self.DataManager or Loader.DataManager
	for passKey, pass in pairs(PremiumConfig.GamePasses) do
		if pass.Id and pass.Id > 0 then
			local ok, result = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.Id)
			end)
			owned[passKey] = (ok and result) == true
			if not ok then
				-- A Marketplace outage must not take away a pass the profile already recorded as bought.
				local passes = DataManager and DataManager:GetValue(player, "GamePasses")
				owned[passKey] = type(passes) == "table" and passes[pass.DataKey] == true
				log:Warn(
					"gamepass %s check for %s failed, saved ownership %s used: %s",
					passKey,
					player.Name,
					tostring(owned[passKey]),
					tostring(result)
				)
			end
		else
			owned[passKey] = false
		end
		if owned[passKey] then self:_persistPass(player, pass.DataKey) end
	end
	-- The lookups yield: a player who left meanwhile was already cleaned up and must not be re-added.
	if not player.Parent then return end
	-- A pass bought this session stays owned even if a cached lookup has not caught up with the purchase yet.
	local previous = self._owns[player.UserId]
	for passKey in pairs(owned) do
		owned[passKey] = owned[passKey] or (previous ~= nil and previous[passKey] == true)
	end
	self._owns[player.UserId] = owned
	self:_grantPassRewards(player)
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

local function starterData(player: Player): { [string]: any }?
	local DataManager = Loader.DataManager
	local data = DataManager and DataManager:GetValue(player, STARTER_KEY)
	return if type(data) == "table" then data else nil
end

-- When the Starter Pack offer ends, or 0 when it isn't (or is no longer) on offer.
function MonetizationService:StarterOfferEndsAt(player: Player): number
	local data = starterData(player)
	if not data or data.Purchased == true or data.Available == false or data.Started ~= true then
		return 0
	end
	local endsAt = (tonumber(data.OfferTime) or 0) + (tonumber(data.Remaining) or 0)
	return if endsAt > os.time() then endsAt else 0
end

function MonetizationService:_publishStarter(player: Player)
	if not player.Parent then return end
	-- Where paid random items are restricted the pack's Skin Ticket is paid as a fixed skin instead (_grantItems),
	-- which the offer names (CrateService:PublishFixedPrizes).
	local endsAt = self:StarterOfferEndsAt(player)
	player:SetAttribute(STARTER_ATTRIBUTE, endsAt)
	if endsAt > 0 then
		task.delay(endsAt - os.time() + 1, function()
			if player.Parent and self:StarterOfferEndsAt(player) == 0 then
				player:SetAttribute(STARTER_ATTRIBUTE, 0)
			end
		end)
	end
end

-- Not before the HUD's offer card is unlocked (LobbyPaceConfig), so the clock never runs on an offer nobody can see.
local function freeInLobby(player: Player): boolean
	local played = tonumber(Loader.DataManager:GetValue(player, "Stats.MatchesPlayed")) or 0
	return played >= LobbyPaceConfig.Unlocks.Offers
		and player:GetAttribute("LobbyGuide") == nil
		and player:GetAttribute("InMatch") ~= true
end

-- The offer clock starts the first time the player is free in a lobby, where the offer can be seen.
function MonetizationService:_startStarter(player: Player)
	self:_publishStarter(player)
	local data = starterData(player)
	if not data or ServerRole.IsMatchServer() or data.Started == true or data.Purchased == true then
		return
	end
	local settled = 0
	while player.Parent and settled < STARTER_SETTLE do
		task.wait(STARTER_CHECK_SECONDS)
		settled = if freeInLobby(player) then settled + STARTER_CHECK_SECONDS else 0
	end
	self:StartStarterOffer(player)
end

-- True while the Starter Pack can still be offered: not bought, not withdrawn, and its clock not run out.
function MonetizationService:StarterOfferOpen(player: Player): boolean
	local data = starterData(player)
	if not data or data.Purchased == true or data.Available == false then
		return false
	end
	return data.Started ~= true or self:StarterOfferEndsAt(player) > 0
end

-- Starts the offer clock now (the lobby guide's Starter Pack step shows the pack); does nothing once it has started.
function MonetizationService:StartStarterOffer(player: Player)
	local data = starterData(player)
	if not player.Parent or not data or ServerRole.IsMatchServer() or data.Started == true or data.Purchased == true then
		return
	end
	Loader.DataManager:SetValue(player, `{STARTER_KEY}.Started`, true)
	Loader.DataManager:SetValue(player, `{STARTER_KEY}.OfferTime`, os.time())
	self:_publishStarter(player)
end

-- A product's reward items. Bought with Robux they are paid random items, so where those are restricted each is
-- paid as its fixed prize at once instead (CrateService:OpenFixedItem) and shown in the reveal. Never yields.
-- False only while nothing has been paid yet: once one item is in, a retry would pay it twice.
function MonetizationService:_grantItems(player: Player, items: { [string]: number }): boolean
	local fixed = not RandomItemPolicy.Cached(player)
	local Crates = Loader.CrateService
	local paid = false
	for itemId, count in items do
		local rewards = if fixed then Crates:OpenFixedItem(player, itemId, count) else nil
		local granted = if fixed then rewards ~= nil else Loader.InventoryService:AddItem(player, itemId, count)
		if granted then
			paid = true
			if rewards then
				Crates:SendResult(player, itemId, rewards, { count = count })
			end
		elseif paid then
			log:Error("bought item %s x%d for %s (%d) could not be granted", itemId, count, player.Name, player.UserId)
		else
			log:Error(
				"bought item %s x%d for %s (%d) not granted; receipt left for a retry",
				itemId,
				count,
				player.Name,
				player.UserId
			)
			return false
		end
	end
	if fixed then
		Crates:PublishFixedPrizes(player)
	end
	return true
end

function MonetizationService:_grantProduct(player: Player, key: string): boolean
	local product = PremiumConfig.Products[key]
	if not product then return false end
	-- A client can prompt any product id itself, so a receipt re-checks the offer: the pack sells once.
	local starter = starterData(player)
	if key == STARTER_KEY and (not starter or starter.Purchased == true) then
		local medals = tonumber(product.Robux) or 0
		notify(player, `That offer isn't available: +{medals} Medals instead`, "info")
		return medals <= 0 or Loader.InventoryService:AddMedals(player, medals, "RobuxRefund:StarterPack")
	end
	local grant: { [string]: any } = product.Grant or {}
	-- Items go first because they are the part that can fail: a false return re-delivers the receipt, which must
	-- not find the Medals already paid.
	if grant.Items and not self:_grantItems(player, grant.Items) then
		return false
	end
	local amount = tonumber(grant.Medals)
	if amount and amount > 0 then
		local CurrencyService = self.CurrencyService or Loader.CurrencyService
		-- Its own sku so bought currency is never summed with earned currency when tuning.
		local sku = "RobuxPack:" .. tostring(key)
		if not CurrencyService or not CurrencyService:Grant(player, "Medals", amount, sku) then
			if not grant.Items then return false end
			log:Error("product %s paid its items but not %d Medals to %s (%d)", key, amount, player.Name, player.UserId)
		end
	end
	local weapon = grant.Weapon and WeaponConfig.Weapons[grant.Weapon]
	if weapon and not Loader.InventoryService:GrantWeapon(player, weapon.id) then
		local medals = tonumber(grant.WeaponDuplicateMedals) or 0
		notify(player, `You already have {weapon.name}: +{medals} Medals instead`, "success")
		if medals > 0 and not Loader.InventoryService:AddMedals(player, medals, "WeaponDuplicate") then
			log:Error(
				"product %s duplicate %s: %d Medals to %s (%d) failed",
				key,
				weapon.id,
				medals,
				player.Name,
				player.UserId
			)
		end
	end
	-- Marked only once paid out: a receipt that fails above is retried, and must still find the pack unbought.
	if key == STARTER_KEY then
		Loader.DataManager:SetValue(player, `{STARTER_KEY}.Purchased`, true)
		self:_publishStarter(player)
	end
	return true
end

-- Pass rewards that live in the profile. Granting is a no-op once owned, so this runs on every refresh.
function MonetizationService:_grantPassRewards(player: Player)
	local owned = self._owns[player.UserId]
	if not owned or not PlayerProfile.IsLoaded(player) then return end
	for passKey, pass in pairs(PremiumConfig.GamePasses) do
		if owned[passKey] and pass.Skin and Loader.InventoryService:GrantCosmetic(player, "Skin", pass.Skin) then
			notify(player, `{pass.Display.Name}: unlocked the {pass.Skin} skin!`, "success")
		end
	end
end

-- The "item" products are the permanent boost tiers; BoostService applies one (only the next tier, else a refund).
function MonetizationService:_grantItem(player: Player, itemId: string): boolean
	local pid = (PremiumConfig.ItemProducts or {})[itemId]
	local BoostService = self.BoostService or Loader.BoostService
	return pid ~= nil and pid > 0 and BoostService ~= nil and BoostService:GrantByProductId(player, pid)
end

local function findSkinByProduct(productKey: string): (string?, SkinProduct?)
	for skinId, skin in PremiumConfig.SkinProducts do
		if skin.Product == productKey then
			return skinId, skin
		end
	end
	return nil, nil
end

local function findWeaponByProduct(productKey: string): string?
	for weaponId, weapon in PremiumConfig.WeaponProducts do
		if weapon.Product == productKey then
			return weaponId
		end
	end
	return nil
end

local function findExplosionByProduct(productKey: string): string?
	for explosionId, explosion in PremiumConfig.ExplosionProducts do
		if explosion.Product == productKey then
			return explosionId
		end
	end
	return nil
end

local function findMedalBundle(productKey: string): MedalBundle?
	for _, bundle in PremiumConfig.MedalBundles do
		if bundle.Product == productKey then
			return bundle
		end
	end
	return nil
end

local function upgradeLevelOf(productKey: string): number?
	for level, step in WeaponUpgradeConfig.Levels do
		if step.product == productKey then
			return level
		end
	end
	return nil
end

function MonetizationService:_grantWeaponUpgrade(player: Player, level: number): boolean
	local DataManager = self.DataManager or Loader.DataManager
	local weaponId = tostring(DataManager:GetValue(player, "PendingWeaponUpgrade") or "")
	local Upgrades = Loader.WeaponUpgradeService
	-- The product must be the one for the weapon's next level: a client can prompt a cheaper level's product itself.
	local granted = weaponId ~= ""
		and Upgrades ~= nil
		and Upgrades:NextLevel(player, weaponId) == level
		and Upgrades:GrantPaidLevel(player, weaponId) ~= nil
	DataManager:SetValue(player, "PendingWeaponUpgrade", "")
	upgradePromptAt[player] = nil
	if granted then
		notify(player, "Weapon upgraded!", "success")
		return true
	end
	-- The Robux is already spent; when the weapon can no longer take a level, its price comes back as Medals.
	local medals = WeaponUpgradeConfig.Levels[level].robux or 0
	notify(player, `That weapon couldn't be upgraded: +{medals} Medals instead`, "info")
	return medals <= 0 or Loader.InventoryService:AddMedals(player, medals, "RobuxRefund:WeaponUpgrade")
end

-- Crates, direct skins, medal bundles and weapon upgrades. Never yields, because it runs inside ReceiptLedger.
local function streakSaveStep(productKey: string): WinStreakConfig.SaveStep?
	for _, step in WinStreakConfig.Save.Steps do
		if step.Product == productKey then
			return step
		end
	end
	return nil
end

function MonetizationService:_grantEconomy(player: Player, productKey: string): boolean
	local double = MatchOffersConfig.DoubleMedals
	if productKey == double.Product then
		if Loader.RewardService:DoublePayout(player) then
			notify(player, "Medals doubled!", "success")
			return true
		end
		-- Nothing left to double by the time the receipt arrived; the Robux comes back as Medals.
		return Loader.InventoryService:AddMedals(player, double.Robux, "RobuxRefund:DoubleMedals")
	end
	local takeover = MatchOffersConfig.BotTakeover
	if productKey == takeover.Product then
		if Loader.RoundService:TakeOverBot(player) then
			notify(player, "You're driving your teammate's tank!", "success")
			return true
		end
		-- The bot was destroyed or the round ended before the receipt; the Robux comes back as Medals.
		notify(player, `No bot left to take over: +{takeover.Robux} Medals instead`, "info")
		return Loader.InventoryService:AddMedals(player, takeover.Robux, "RobuxRefund:BotTakeover")
	end
	local airdrop = MatchOffersConfig.SpectatorAirdrop
	if productKey == airdrop.Product then
		if Loader.FieldService:CallAirdrop(player, "Robux") then
			return true
		end
		-- The player came back, the match ended or the crates filled up before the receipt; the Robux comes back as
		-- Medals.
		notify(player, `You can't call an airdrop now: +{airdrop.Robux} Medals instead`, "info")
		return Loader.InventoryService:AddMedals(player, airdrop.Robux, "RobuxRefund:SpectatorAirdrop")
	end
	local respawn = MatchOffersConfig.StageRespawn
	if productKey == respawn.Product then
		if Loader.RoundService:Respawn(player) then
			notify(player, "Back in the fight!", "success")
			return true
		end
		-- The stage ended before the receipt arrived; the Robux comes back as Medals.
		notify(player, `The stage already ended: +{respawn.Robux} Medals instead`, "info")
		return Loader.InventoryService:AddMedals(player, respawn.Robux, "RobuxRefund:StageRespawn")
	end
	if productKey == SupplyDropConfig.SkipProduct then
		if Loader.SupplyDropService:Skip(player) then
			notify(player, "Supply Drop unlocked!", "success")
			return true
		end
		-- The recharge ended between the prompt and the receipt, or the account may not buy random items; the Robux
		-- comes back as Medals.
		local why = if RandomItemPolicy.Cached(player) then "The recharge already ended" else "Not available for your account"
		notify(player, `{why}: +{SupplyDropConfig.SkipRobux} Medals instead`, "info")
		return Loader.InventoryService:AddMedals(player, SupplyDropConfig.SkipRobux, "RobuxRefund:SupplySkip")
	end
	if productKey == StageConfig.DailySkipProduct then
		if Loader.StageService:GrantSkip(player) then
			return true
		end
		-- Every challenge was cleared between the prompt and the receipt; the Robux comes back as Medals.
		notify(player, `Nothing left to skip today: +{StageConfig.DailySkipRobux} Medals instead`, "info")
		return Loader.InventoryService:AddMedals(player, StageConfig.DailySkipRobux, "RobuxRefund:DailySkip")
	end
	local upgradeLevel = upgradeLevelOf(productKey)
	if upgradeLevel then
		return self:_grantWeaponUpgrade(player, upgradeLevel)
	end
	local draft = DRAFT_PRODUCTS[productKey]
	if draft then
		local delivered = if draft.action == "reroll"
			then Loader.DraftService:PaidReroll(player)
			else Loader.DraftService:PaidTakeAll(player)
		if delivered then
			return true
		end
		-- The hand moved on between the prompt and the receipt; the Robux comes back as Medals.
		notify(player, `That roll has moved on: +{draft.refund} Medals instead`, "info")
		return Loader.InventoryService:AddMedals(player, draft.refund, "RobuxRefund:Draft")
	end
	local saveStep = streakSaveStep(productKey)
	if saveStep then
		local isTodaysStep = Loader.WinStreakService:SaveStep(player).Product == productKey
		if isTodaysStep and Loader.WinStreakService:RestoreLost(player) then
			notify(player, "Streak saved!", "success")
			return true
		end
		-- The offer ran out between the prompt and the receipt; the Robux comes back as Medals.
		notify(player, `That streak can't be saved any more: +{saveStep.Robux} Medals instead`, "info")
		return Loader.InventoryService:AddMedals(player, saveStep.Robux, "RobuxRefund:StreakSave")
	end
	local Inventory = Loader.InventoryService
	local crate, pack = CrateConfig.FindPack(productKey)
	if crate and pack then
		local rewards = Loader.CrateService:OpenPaid(player, crate.id, pack.count)
		if not rewards then
			-- A crate that can't open now never will on a retry, so the Robux comes back as Medals.
			local why = if RandomItemPolicy.Cached(player)
				then "That crate couldn't open"
				else "Crates are not available for your account"
			notify(player, `{why}: +{pack.robux or 0} Medals instead`, "info")
			return Inventory:AddMedals(player, pack.robux or 0, "RobuxRefund:Crate")
		end
		Loader.CrateService:SendResult(player, crate.id, rewards, { count = pack.count })
		return true
	end
	local skinId, skin = findSkinByProduct(productKey)
	if skinId and skin then
		if Inventory:GrantCosmetic(player, "Skin", skinId) then
			notify(player, `Unlocked the {skin.Name} skin!`, "success")
			return true
		end
		local tier = PremiumConfig.SkinTiers[skin.Tier]
		local medals = if tier then tier.DuplicateMedals else 0
		notify(player, `You already own {skin.Name}: +{medals} Medals instead`, "success")
		return medals <= 0 or Inventory:AddMedals(player, medals, "SkinDuplicate")
	end
	local weaponId = findWeaponByProduct(productKey)
	if weaponId then
		local name = WeaponConfig.Weapons[weaponId].name
		if Inventory:GrantWeapon(player, weaponId) then
			notify(player, `Unlocked {name}!`, "success")
			return true
		end
		local medals = PremiumConfig.WeaponProducts[weaponId].Robux
		notify(player, `You already own {name}: +{medals} Medals instead`, "success")
		return Inventory:AddMedals(player, medals, "WeaponDuplicate")
	end
	local explosionId = findExplosionByProduct(productKey)
	if explosionId then
		if Inventory:GrantCosmetic(player, "Explosion", explosionId) then
			notify(player, "Unlocked a new explosion!", "success")
			return true
		end
		local medals = PremiumConfig.ExplosionProducts[explosionId].Robux
		notify(player, `You already own that explosion: +{medals} Medals instead`, "success")
		return Inventory:AddMedals(player, medals, "ExplosionDuplicate")
	end
	local bundle = findMedalBundle(productKey)
	if bundle then
		if not Inventory:AddMedals(player, bundle.Medals, `RobuxPack:{productKey}`) then
			return false
		end
		notify(player, `+{bundle.Medals} Medals!`, "success")
		return true
	end
	return false
end

function MonetizationService:_grantById(player: Player, pid: number): boolean
	if productIdToKey[pid] then return self:_grantProduct(player, productIdToKey[pid]) end
	if productIdToItem[pid] then return self:_grantItem(player, productIdToItem[pid]) end
	if productIdToEconomyKey[pid] then return self:_grantEconomy(player, productIdToEconomyKey[pid]) end
	local BoostService = self.BoostService or Loader.BoostService
	if BoostService and typeof(BoostService.GrantByProductId) == "function" then
		return BoostService:GrantByProductId(player, pid)
	end
	return false
end

function MonetizationService:_processReceipt(receiptInfo: any)
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player or not player:GetAttribute("DataLoaded") then return Enum.ProductPurchaseDecision.NotProcessedYet end
	local DataManager = self.DataManager or Loader.DataManager
	local profile = DataManager and DataManager:GetProfile(player)
	local pid = receiptInfo.ProductId
	local purchaseId = tostring(receiptInfo.PurchaseId)
	return ReceiptLedger.Process(profile, purchaseId, function()
		local granted = self:_grantById(player, pid)
		if not granted then
			log:Warn(
				"receipt %s: product %s for %s (%d) not granted; Roblox retries it",
				purchaseId,
				tostring(pid),
				player.Name,
				player.UserId
			)
		end
		return granted
	end)
end

-- Kind-tagged shapes are matched before a bare `key`, because a kind-tagged payload can also
-- carry a `key` and would otherwise be misread as a consumable.
function MonetizationService:_resolveProductId(data: any): number
	if type(data) ~= "table" then return 0 end
	if data.kind == "item" and data.id then
		return (PremiumConfig.ItemProducts or {})[data.id] or 0
	end
	local economyKey = self:_economyKey(data)
	if economyKey then
		return DevProducts.Pending[economyKey] or 0
	end
	if data.key then
		local product = PremiumConfig.Products[data.key]
		return (product and product.Id) or 0
	end
	return 0
end

-- The product key a crate, skin or medal payload asks for. The client names the offer, never the reward.
function MonetizationService:_economyKey(data: any): string?
	if data.kind == "crate" and type(data.crateId) == "string" and type(data.count) == "number" then
		local crate = CrateConfig.Crates[data.crateId]
		for _, pack in (if crate then crate.packs else {}) do
			if pack.product and pack.count == data.count then return pack.product end
		end
	elseif data.kind == "skin" and type(data.id) == "string" then
		local skin = PremiumConfig.SkinProducts[data.id]
		return skin and skin.Product
	elseif data.kind == "weapon" and type(data.id) == "string" then
		local weapon = PremiumConfig.WeaponProducts[data.id]
		return weapon and weapon.Product
	elseif data.kind == "explosion" and type(data.id) == "string" then
		local explosion = PremiumConfig.ExplosionProducts[data.id]
		return explosion and explosion.Product
	elseif data.kind == "medals" and type(data.id) == "string" then
		local bundle = PremiumConfig.MedalBundles[data.id]
		return bundle and bundle.Product
	elseif data.kind == "streakSave" and type(data.product) == "string" and streakSaveStep(data.product) then
		return data.product
	elseif data.kind == "dailySkip" then
		return StageConfig.DailySkipProduct
	elseif data.kind == "doubleMedals" then
		return MatchOffersConfig.DoubleMedals.Product
	elseif data.kind == "botTakeover" then
		return MatchOffersConfig.BotTakeover.Product
	elseif data.kind == "spectatorAirdrop" then
		return MatchOffersConfig.SpectatorAirdrop.Product
	elseif data.kind == "stageRespawn" then
		return MatchOffersConfig.StageRespawn.Product
	elseif data.kind == "supplySkip" then
		return SupplyDropConfig.SkipProduct
	elseif data.kind == "draft" then
		for key, draft in DRAFT_PRODUCTS do
			if draft.action == data.action then
				return key
			end
		end
	end
	return nil
end

-- Refusal text when an economy offer must not be prompted for this player, else nil.
function MonetizationService:_economyRefusal(player: Player, data: any): string?
	if data.kind == "spectatorAirdrop" then
		return Loader.FieldService:AirdropCallRefusal(player)
	end
	if data.kind == "crate" then
		if not Loader.CrateService:CanSell(tostring(data.crateId)) then return "Coming soon!" end
		if not RandomItemPolicy.IsAllowed(player) then return "Crates are not available for your account." end
	elseif DIRECT_KINDS[data.kind] and RandomItemPolicy.IsAllowed(player) then
		return "Win it from the crates in the shop."
	elseif data.kind == "skin" and Loader.InventoryService:Owns(player, "Skin", tostring(data.id)) then
		return "You already own that skin."
	elseif data.kind == "weapon" and Loader.InventoryService:OwnsWeapon(player, tostring(data.id)) then
		return "You already own that weapon."
	elseif data.kind == "explosion" and Loader.InventoryService:Owns(player, "Explosion", tostring(data.id)) then
		return "You already own that explosion."
	elseif data.kind == "streakSave" and not Loader.WinStreakService:CanRestore(player) then
		return "There is no streak to save."
	elseif data.kind == "dailySkip" and not Loader.StageService:CanSkip(player, data.id) then
		return "That challenge is already done."
	elseif data.kind == "doubleMedals" and not Loader.RewardService:CanDouble(player) then
		return "That match's Medals can't be doubled any more."
	elseif data.kind == "botTakeover" and not Loader.RoundService:CanTakeOver(player) then
		return "There's no bot teammate to take over."
	elseif data.kind == "stageRespawn" and not Loader.RoundService:CanRespawn(player) then
		return "There's nothing to respawn right now."
	elseif data.kind == "supplySkip" and not RandomItemPolicy.IsAllowed(player) then
		return "Not available for your account."
	elseif data.kind == "supplySkip" and not Loader.SupplyDropService:CanSkip(player) then
		return "There's nothing locked to open."
	elseif data.kind == "draft" and not Loader.DraftService:CanBuy(player, tostring(data.action)) then
		return "That roll has moved on."
	end
	return nil
end

function MonetizationService:_fakeGrant(player: Player, data: any): boolean
	if type(data) ~= "table" then return false end
	if data.kind == "item" and data.id then return self:_grantItem(player, data.id) end
	local economyKey = self:_economyKey(data)
	if economyKey then return self:_grantEconomy(player, economyKey) end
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
		if not ok then
			log:Warn("boost prompt %d for %s failed: %s", tier.DevProductId, player.Name, tostring(err))
			notify(player, "Something went wrong.", "error")
		end
	else
		notify(player, "Coming soon!", "info")
	end
end

-- The product depends on the weapon's current level, and the receipt must know the weapon.
function MonetizationService:_onPromptWeaponUpgrade(player: Player, weaponId: any)
	local Upgrades = Loader.WeaponUpgradeService
	if type(weaponId) ~= "string" or not Upgrades then
		notify(player, "Something went wrong.", "error")
		return
	end
	local level, reason = Upgrades:NextLevel(player, weaponId)
	local step = if level then WeaponUpgradeConfig.Levels[level] else nil
	local productKey = step and step.product
	if not level or not productKey then
		notify(player, reason or "That weapon can't be upgraded.", "info")
		return
	end
	local DataManager = self.DataManager or Loader.DataManager
	local openedAt = upgradePromptAt[player]
	local pending = tostring(DataManager:GetValue(player, "PendingWeaponUpgrade") or "")
	if pending ~= "" and openedAt and os.clock() - openedAt < UPGRADE_LOCK_SECONDS then
		notify(player, "Your last upgrade is still going through - try again in a moment.", "info")
		return
	end
	upgradePromptAt[player] = os.clock()
	if DataManager:SetValue(player, "PendingWeaponUpgrade", weaponId) == nil then
		notify(player, "Something went wrong.", "error")
		return
	end
	local pid = DevProducts.Pending[productKey] or 0
	if pid > 0 then
		local ok, err = pcall(function() MarketplaceService:PromptProductPurchase(player, pid) end)
		if not ok then
			log:Warn("upgrade prompt %d for %s failed: %s", pid, player.Name, tostring(err))
			notify(player, "Something went wrong.", "error")
		end
	elseif FAKE_PURCHASES then
		self:_grantWeaponUpgrade(player, level)
	else
		notify(player, "Coming soon!", "info")
	end
end

function MonetizationService:_onPromptProduct(player: Player, data: any)
	if type(data) == "table" and data.kind == "boost" and data.boost then
		return self:_onPromptBoost(player, data.boost)
	end
	if type(data) == "table" and data.kind == "weaponUpgrade" then
		return self:_onPromptWeaponUpgrade(player, data.weaponId)
	end
	-- The Streak Save sold is the player's price step for today, whatever the client asked for.
	if type(data) == "table" and data.kind == "streakSave" then
		data = { kind = "streakSave", product = Loader.WinStreakService:SaveStep(player).Product }
	end
	if type(data) == "table" and self:_economyKey(data) then
		local refusal = self:_economyRefusal(player, data)
		if refusal then notify(player, refusal, "info"); return end
		if data.kind == "dailySkip" then Loader.StageService:SetSkipTarget(player, tostring(data.id)) end
		if data.kind == "stageRespawn" then Loader.RoundService:HoldRespawn(player) end
	end
	if type(data) == "table" and data.key == STARTER_KEY and self:StarterOfferEndsAt(player) == 0 then
		notify(player, "That offer has ended.", "info")
		return
	end
	local productId = self:_resolveProductId(data)
	if productId and productId > 0 then
		local ok, err = pcall(function() MarketplaceService:PromptProductPurchase(player, productId) end)
		if not ok then
			log:Warn("product prompt %d for %s failed: %s", productId, player.Name, tostring(err))
			notify(player, "Something went wrong.", "error")
		end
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
		self:_grantPassRewards(player)
		notify(player, "Unlocked! (dev free)", "success")
		return
	end
	if id > 0 then
		local ok, err = pcall(function() MarketplaceService:PromptGamePassPurchase(player, id) end)
		if not ok then
			log:Warn("gamepass prompt %d for %s failed: %s", id, player.Name, tostring(err))
			notify(player, "Something went wrong.", "error")
		end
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
	local economyKeys: { string } = {}
	for _, crate in CrateConfig.Crates do
		for _, pack in crate.packs do
			if pack.product then table.insert(economyKeys, pack.product) end
		end
	end
	for _, skin in PremiumConfig.SkinProducts do table.insert(economyKeys, skin.Product) end
	for _, bundle in PremiumConfig.MedalBundles do table.insert(economyKeys, bundle.Product) end
	for _, weapon in PremiumConfig.WeaponProducts do table.insert(economyKeys, weapon.Product) end
	for _, explosion in PremiumConfig.ExplosionProducts do table.insert(economyKeys, explosion.Product) end
	for _, step in WeaponUpgradeConfig.Levels do
		if step.product then table.insert(economyKeys, step.product) end
	end
	for _, step in WinStreakConfig.Save.Steps do
		table.insert(economyKeys, step.Product)
	end
	for key in DRAFT_PRODUCTS do
		table.insert(economyKeys, key)
	end
	table.insert(economyKeys, StageConfig.DailySkipProduct)
	table.insert(economyKeys, MatchOffersConfig.DoubleMedals.Product)
	table.insert(economyKeys, MatchOffersConfig.BotTakeover.Product)
	table.insert(economyKeys, MatchOffersConfig.SpectatorAirdrop.Product)
	table.insert(economyKeys, MatchOffersConfig.StageRespawn.Product)
	table.insert(economyKeys, SupplyDropConfig.SkipProduct)
	for _, key in economyKeys do
		local pid = DevProducts.Pending[key] or 0
		if pid > 0 then productIdToEconomyKey[pid] = key end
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
		if not PacketGuard.allow(player, "PromptProduct", PROMPT_GAP) then return end
		local ok, err = pcall(function() self:_onPromptProduct(player, data) end)
		if not ok then log:Error("PromptProduct from %s errored: %s", player.Name, tostring(err)) end
	end)
	PromptGamepassPacket.OnServerEvent:Connect(function(player, data)
		if not PacketGuard.allow(player, "PromptGamepass", PROMPT_GAP) then return end
		local ok, err = pcall(function() self:_onPromptGamepass(player, data) end)
		if not ok then log:Error("PromptGamepass from %s errored: %s", player.Name, tostring(err)) end
	end)
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId, productId, isPurchased)
		local player = Players:GetPlayerByUserId(userId)
		-- Only an upgrade prompt's own cancel may clear it: another product's cancel can land while an upgrade
		-- receipt is still on its way, which would then pay the refund instead of the upgrade.
		local economyKey = productIdToEconomyKey[productId]
		local isUpgrade = economyKey ~= nil and upgradeLevelOf(economyKey) ~= nil
		if not isPurchased and isUpgrade and player and PlayerProfile.IsLoaded(player) then
			Loader.DataManager:SetValue(player, "PendingWeaponUpgrade", "")
			upgradePromptAt[player] = nil
		end
	end)
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, gamePassId, wasPurchased)
		if not wasPurchased or not player.Parent then return end
		for passKey, pass in pairs(PremiumConfig.GamePasses) do
			if pass.Id == gamePassId then
				local owned = self._owns[player.UserId] or {}
				self._owns[player.UserId] = owned
				owned[passKey] = true
				self:_persistPass(player, pass.DataKey)
			end
		end
		task.spawn(function() self:_refresh(player) end)
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function() self:_refresh(player) end)
	end
	Players.PlayerAdded:Connect(function(player)
		task.spawn(function() self:_refresh(player) end)
	end)
	RandomItemPolicy.Changed:Connect(function(player: Player)
		self:_publishStarter(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		self._owns[player.UserId] = nil
		upgradePromptAt[player] = nil
	end)
	PlayerProfile.OnLoaded(function(player)
		self:_startStarter(player)
	end)
end

return MonetizationService
