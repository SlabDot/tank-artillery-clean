--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local CrateRoller = require("@game/ServerScriptService/Modules/Economy/CrateRoller")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")
local Arsenal = require("@game/ServerScriptService/Modules/Weapons/Arsenal")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local SubscriptionConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/SubscriptionConfig")
local SupplyDropConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/SupplyDropConfig")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local OpenCrate = Packet("OpenCrate")
local CrateResult = Packet("CrateResult")
local DupeMeters = Packet("DupeMeters")
local ClaimDupeMeter = Packet("ClaimDupeMeter")
local Notify = Packet("Notify")

local OPEN_GAP = 0.3
-- Where paid random items are restricted, `FixedPrize_<id>` ("Kind:id" or "Medals:<n>") names what each of these
-- pays instead, so the Starter Pack and the Club road show it before anything is bought.
local FIXED_PRIZE_PREFIX = "FixedPrize_"
local FIXED_PRIZE_IDS = table.clone(SubscriptionConfig.RoadCrates)
table.insert(FIXED_PRIZE_IDS, "SkinTicket")
-- There is no request packet, so the join-time push is repeated in case it lands before the client listens.
local RESEND_DELAYS = { 3, 10 }
local GRANTABLE: { [string]: boolean } =
	{ Skin = true, Explosion = true, Sticker = true, Weapon = true, WeaponXp = true, Medals = true, Keys = true }
local DROP_EXISTS: { [string]: (id: string) -> boolean } = {
	Skin = SkinConfig.Exists,
	Explosion = ExplosionConfig.Exists,
	Sticker = function(id: string): boolean
		return StickerConfig.Get(id) ~= nil
	end,
	Weapon = function(id: string): boolean
		return WeaponConfig.Weapons[id] ~= nil
	end,
}

type Reward = { kind: string, id: string, amount: number, duplicate: boolean? }

local CrateService = {}

local log = Log.new("CrateService")
local lastOpen: { [Player]: number } = {}
-- What each crate of the last roll gave on its own (rewards merges repeats), sent with the result so the reveal can
-- roll every crate.
local lastRolls: { [Player]: { Reward } } = {}

local function addReward(rewards: { Reward }, kind: string, id: string, amount: number, duplicate: boolean?)
	for _, reward in rewards do
		if reward.kind == kind and reward.id == id and reward.duplicate == duplicate then
			reward.amount += amount
			return
		end
	end
	table.insert(rewards, { kind = kind, id = id, amount = amount, duplicate = duplicate })
end

local function dropWeight(drop: CrateConfig.Drop): number
	return drop.weight
end

local function coinWeight(roll: RewardsConfig.CoinRoll): number
	return roll.weight
end

local function grantWeaponXp(player: Player, amount: number, rewards: { Reward }, fixed: boolean?): boolean
	local owned = Arsenal.ForPlayer(player)
	if #owned == 0 then
		return false
	end
	local weaponId = if fixed then owned[1] else owned[math.random(#owned)]
	Loader.WeaponUpgradeService:AddXp(player, weaponId, amount)
	Loader.WeaponUpgradeService:SendLevels(player)
	addReward(rewards, "WeaponXp", weaponId, amount)
	return true
end

local function meterOf(player: Player, crateId: string): number
	local value = Loader.DataManager:GetValue(player, `CrateDupeMeter.{crateId}`)
	return if type(value) == "number" and value == value then math.max(0, math.floor(value)) else 0
end

local function fillMeter(player: Player, crateId: string?)
	local goal = crateId and CrateConfig.DupeMeter[crateId]
	if not crateId or not goal or meterOf(player, crateId) >= goal then
		return
	end
	local DataManager = Loader.DataManager
	if type(DataManager:GetValue(player, "CrateDupeMeter")) ~= "table" then
		if DataManager:SetValue(player, "CrateDupeMeter", {}) == nil then
			return
		end
	end
	DataManager:SetValue(player, `CrateDupeMeter.{crateId}`, meterOf(player, crateId) + 1)
end

local function applyDrop(
	player: Player,
	drop: CrateConfig.Drop,
	rewards: { Reward },
	source: string,
	meterCrate: string?,
	owed: { medals: number }?,
	fixed: boolean?
): boolean
	local Inventory = Loader.InventoryService
	if drop.kind == "WeaponXp" then
		return grantWeaponXp(player, drop.amount or 0, rewards, fixed)
	end
	if drop.kind == "Skin" or drop.kind == "Explosion" or drop.kind == "Sticker" or drop.kind == "Weapon" then
		local granted = if drop.kind == "Weapon"
			then Inventory:GrantWeapon(player, drop.id)
			else Inventory:GrantCosmetic(player, drop.kind, drop.id)
		if granted then
			addReward(rewards, drop.kind, drop.id, 1)
			return true
		end
		if drop.kind == "Weapon" and drop.duplicateXp then
			Loader.WeaponUpgradeService:AddXp(player, drop.id, drop.duplicateXp)
			Loader.WeaponUpgradeService:SendLevels(player)
			addReward(rewards, "WeaponXp", drop.id, drop.duplicateXp)
			return true
		end
		local medals = drop.duplicateMedals or 0
		fillMeter(player, meterCrate)
		local boost = CrateConfig.DuplicateXpBoost
		if medals > 0 and not fixed and math.random() < boost.Chance then
			local seconds = math.clamp(medals * boost.SecondsPerMedal, boost.MinSeconds, boost.MaxSeconds)
			if Inventory:AddXpBoost(player, seconds) then
				addReward(rewards, "XpBoost", drop.id, seconds, true)
				return true
			end
		end
		if medals > 0 and owed then
			owed.medals += medals
			addReward(rewards, "Medals", drop.id, medals, true)
		elseif medals > 0 then
			if not Inventory:AddMedals(player, medals, "CrateDuplicate") then
				return false
			end
			addReward(rewards, "Medals", drop.id, medals, true)
		end
		return true
	end
	local amount = drop.amount or 1
	local kind = drop.kind :: string
	if not Inventory:GrantOne(player, { kind = kind :: any, amount = amount }, source) then
		return false
	end
	addReward(rewards, kind, drop.id, amount)
	return true
end

local function contentsDefined(drops: { CrateConfig.Drop }?): boolean
	if not drops or #drops == 0 or CrateConfig.TotalWeight(drops) <= 0 then
		return false
	end
	for _, drop in drops do
		if not GRANTABLE[drop.kind] then
			return false
		end
	end
	return true
end

-- A crate or item whose drops name a kind this service can't grant would quietly refuse to open ("Coming soon") for
-- everyone, so it is reported loudly on start instead of being found by players.
local function checkContents(where: string, id: string, drops: { CrateConfig.Drop }?)
	if not drops then
		return
	end
	if #drops == 0 or CrateConfig.TotalWeight(drops) <= 0 then
		log:Error("%s %s has no weighted drops: it will never open", where, id)
		return
	end
	local bad: { [string]: boolean } = {}
	for _, drop in drops do
		if not GRANTABLE[drop.kind] and not bad[drop.kind] then
			bad[drop.kind] = true
			log:Error("%s %s has a %s drop CrateService can't grant: it will never open", where, id, tostring(drop.kind))
		end
		local exists = DROP_EXISTS[drop.kind]
		if exists and not exists(drop.id) then
			log:Error("%s %s drops unknown %s %s: it would always pay as a duplicate", where, id, drop.kind, drop.id)
		end
	end
end

-- The references outside the drop tables that would otherwise fail quietly at open time.
local function checkReferences()
	for id, item in CrateConfig.Items do
		if not item.opener then
			log:Warn("Item %s has no opener: it shows Coming soon", id)
		elseif item.opener == "PickCard" and not RewardsConfig.PickCards[id] then
			log:Error("Item %s opens as a Pick Any Card but has no RewardsConfig.PickCards entry", id)
		end
	end
	if not CrateConfig.Crates[CrateConfig.SkinTicketCrate] then
		log:Error("SkinTicketCrate %s is not a crate: every Skin Ticket pays its fallback Medals", CrateConfig.SkinTicketCrate)
	end
	for crateId in CrateConfig.DupeMeter do
		if not CrateConfig.Crates[crateId] then
			log:Error("DupeMeter names unknown crate %s", crateId)
		end
	end
	for _, weaponId in CrateConfig.Starter.weapons do
		if not WeaponConfig.Weapons[weaponId] then
			log:Error("Starter crate names unknown weapon %s", weaponId)
		end
	end
end

local function owns(player: Player, drop: CrateConfig.Drop): boolean
	local Inventory = Loader.InventoryService
	if drop.kind == "Weapon" then
		return Inventory:OwnsWeapon(player, drop.id)
	elseif drop.kind == "Skin" or drop.kind == "Explosion" or drop.kind == "Sticker" then
		return Inventory:Owns(player, drop.kind, drop.id)
	end
	return false
end

-- The one prize a paid random reward gives instead where paid random items are not allowed, so nothing is left to
-- chance: its most likely drop the player does not have yet, else its most likely drop. Ties go to the first listed.
local function fixedDrop(player: Player, drops: { CrateConfig.Drop }): CrateConfig.Drop?
	local best: CrateConfig.Drop? = nil
	local bestOwned = true
	for _, drop in drops do
		local owned = owns(player, drop)
		local better = best == nil
			or (bestOwned and not owned)
			or (owned == bestOwned and drop.weight > (best :: CrateConfig.Drop).weight)
		if better then
			best, bestOwned = drop, owned
		end
	end
	return best
end

local function fixedAmount(rolls: { RewardsConfig.CoinRoll }): number
	local best: RewardsConfig.CoinRoll? = nil
	for _, roll in rolls do
		if not best or roll.weight > best.weight then
			best = roll
		end
	end
	return if best then best.amount else 0
end

-- `fixed` gives `fixedDrop` every time instead of rolling.
local function rollDrops(
	player: Player,
	drops: { CrateConfig.Drop },
	count: number,
	source: string,
	meterCrate: string?,
	fixed: boolean?
): ({ Reward }, number)
	local rewards: { Reward } = {}
	local rolls: { Reward } = {}
	local failed = 0
	-- Duplicate Medals are paid as one grant, so a 10-crate open logs one economy event instead of one per duplicate.
	local owed = { medals = 0 }
	for _ = 1, count do
		local drop = if fixed then fixedDrop(player, drops) else CrateRoller.Pick(drops, dropWeight)
		local one: { Reward } = {}
		if drop and applyDrop(player, drop, one, source, meterCrate, owed, fixed) then
			for _, reward in one do
				addReward(rewards, reward.kind, reward.id, reward.amount, reward.duplicate)
				table.insert(rolls, table.clone(reward))
			end
		else
			failed += 1
			local what = if drop then `{drop.kind} {drop.id}` else "no drop"
			log:Error("a %s roll (%s) granted nothing: the grant failed", source, what)
		end
	end
	if owed.medals > 0 and not Loader.InventoryService:AddMedals(player, owed.medals, "CrateDuplicate") then
		log:Error("paying %d duplicate Medals from %s failed; the Medals are lost", owed.medals, source)
	end
	lastRolls[player] = rolls
	return rewards, failed
end

local function unownedPaidSkins(player: Player): { CrateConfig.Drop }
	local crate = CrateConfig.Crates[CrateConfig.SkinTicketCrate]
	local pool = {}
	for _, drop in (if crate then crate.drops else {}) do
		if drop.kind == "Skin" and not Loader.InventoryService:Owns(player, "Skin", drop.id) then
			table.insert(pool, drop)
		end
	end
	return pool
end

local function openSkinTickets(player: Player, count: number, fixed: boolean?): ({ Reward }, number)
	local rewards: { Reward } = {}
	local failed = 0
	local consolation = CrateConfig.Crates[CrateConfig.SkinTicketConsolationCrate]
	local chance = CrateConfig.SkinTicketChance
	for _ = 1, count do
		-- A fixed prize (where paid random items are not allowed) is the named skin the Starter Pack shows before the buy.
		local lucky = fixed or math.random() < chance
		local pool = if lucky or not consolation then unownedPaidSkins(player) else consolation.drops
		local drop = if fixed then fixedDrop(player, pool) else CrateRoller.Pick(pool, dropWeight)
		local fallback = CrateConfig.SkinTicketFallbackMedals
		if drop then
			if not applyDrop(player, drop, rewards, "SkinTicket", nil, nil, fixed) then
				failed += 1
				log:Error("a Skin Ticket roll (%s %s) granted nothing: the grant failed", drop.kind, drop.id)
			end
		elseif Loader.InventoryService:AddMedals(player, fallback, "CrateDuplicate") then
			addReward(rewards, "Medals", "SkinTicket", fallback, true)
		else
			failed += 1
			log:Error("a Skin Ticket granted nothing: paying its %d fallback Medals failed", fallback)
		end
	end
	return rewards, failed
end

local function rollCoins(rolls: { RewardsConfig.CoinRoll }): number
	local roll = CrateRoller.Pick(rolls, coinWeight)
	return if roll then roll.amount else 0
end

-- A whole Pick Any Card hand, shuffled: every card rolled from the table, with at least `big` of them rolled from its
-- upper half.
local function rollHand(card: { Cards: number, BigCards: number?, Amounts: { RewardsConfig.CoinRoll } }): { number }
	local sorted = table.clone(card.Amounts)
	table.sort(sorted, function(a, b)
		return a.amount < b.amount
	end)
	local upper = table.move(sorted, math.floor(#sorted / 2) + 1, #sorted, 1, {})
	local hand: { number } = {}
	for index = 1, card.Cards do
		local rolls = if index <= (card.BigCards or 0) then upper else card.Amounts
		table.insert(hand, rollCoins(rolls))
	end
	for index = #hand, 2, -1 do
		local swap = math.random(index)
		hand[index], hand[swap] = hand[swap], hand[index]
	end
	return hand
end

local function openCoinRolls(
	player: Player,
	itemId: string,
	count: number,
	fixed: boolean?
): ({ Reward }, { number }?, number)
	local rewards: { Reward } = {}
	local unpicked: { number }? = nil
	local failed = 0
	for _ = 1, count do
		local amount: number
		local card = RewardsConfig.PickCards[itemId]
		if fixed then
			amount = fixedAmount(if card then card.Amounts else RewardsConfig.CoinGacha)
		elseif card then
			local hand = rollHand(card)
			amount = table.remove(hand, 1) or 0
			unpicked = hand
		else
			amount = rollCoins(RewardsConfig.CoinGacha)
		end
		if amount > 0 and Loader.InventoryService:AddMedals(player, amount, itemId) then
			addReward(rewards, "Medals", "Medals", amount)
		else
			failed += 1
			log:Error("opening %s granted nothing: paying its %d Medals failed", itemId, amount)
		end
	end
	return rewards, unpicked, failed
end

function CrateService:CanSell(crateId: string): boolean
	local crate = CrateConfig.Crates[crateId]
	return crate ~= nil and crate.enabled and contentsDefined(crate.drops)
end

function CrateService:CanOpenItem(itemId: string): boolean
	local item = CrateConfig.Items[itemId]
	if not item or not item.opener then
		return false
	end
	return item.opener ~= "Drops" or contentsDefined(item.drops)
end

-- Opens purchased crates at once. Never yields: MonetizationService calls it inside a receipt.
function CrateService:OpenPaid(player: Player, crateId: string, count: number): { Reward }?
	local crate = CrateConfig.Crates[crateId]
	if not crate or not crate.enabled or not contentsDefined(crate.drops) or not PlayerProfile.IsLoaded(player) then
		return nil
	end
	-- Checked again at grant time: a client can prompt a crate's product id without the shop's checks.
	if not RandomItemPolicy.Cached(player) then
		log:Warn("%s crate bought with Robux by an account without paid random items allowed; refused", crateId)
		return nil
	end
	local rewards, failed = rollDrops(player, crate.drops, count, `Crate:{crateId}`, crateId)
	if count > 0 and failed >= count then
		lastRolls[player] = nil
		log:Error("every roll of a bought %s crate purchase failed; refused so it is refunded", crateId)
		return nil
	end
	log:Info("%s opened %d %s crate(s)", player.Name, count, crateId)
	return rewards
end

-- Opens crates bought with Medals. Medal-bought crates count as paid random items, because Medals are sold for Robux.
function CrateService:OpenWithMedals(player: Player, crateId: string, count: number): (boolean, string?)
	local crate = CrateConfig.Crates[crateId]
	local pack = if crate then CrateConfig.MedalPack(crate, count) else nil
	if not crate or not pack then
		log:Warn("a client asked to buy %d of %s for Medals, which is not for sale; refused", count, tostring(crateId))
		return false, "ComingSoon"
	end
	if not crate.enabled or not contentsDefined(crate.drops) then
		return false, "ComingSoon"
	end
	if not RandomItemPolicy.IsAllowed(player) then
		log:Warn("%s crate asked for with Medals by an account without paid random items allowed; refused", crateId)
		return false, "NotAllowed"
	end
	local price = pack.medals :: number
	if not Loader.InventoryService:TakeMedals(player, price, `CrateOpen:{crateId}`) then
		return false, "NeedMedals"
	end
	local rewards, failed = rollDrops(player, crate.drops, count, `MedalCrate:{crateId}`, crateId)
	if failed >= count then
		lastRolls[player] = nil
		if not Loader.InventoryService:AddMedals(player, price, "CrateRefund") then
			log:Error("every %s roll failed and so did the %d Medal refund; the Medals are lost", crateId, price)
		end
		return false, "GrantFailed"
	end
	-- A pack's discount is kept on the rolls that landed: only the failed rolls' share of the price comes back.
	local refund = math.floor(price * failed / count)
	if refund > 0 and not Loader.InventoryService:AddMedals(player, refund, "CrateRefund") then
		log:Error("some %s rolls failed and so did the %d Medal partial refund; the Medals are lost", crateId, refund)
	end
	log:Info("%s opened %d %s crate(s) for medals", player.Name, count, crateId)
	self:SendResult(player, crateId, rewards, { count = count })
	return true, nil
end

-- Gives `count` of crate `crateId`'s fixed prize (fixedDrop) instead of opening it. Never yields.
function CrateService:OpenFixedCrate(player: Player, crateId: string, count: number): { Reward }?
	local crate = CrateConfig.Crates[crateId]
	if not crate or not contentsDefined(crate.drops) or not PlayerProfile.IsLoaded(player) then
		return nil
	end
	return (rollDrops(player, crate.drops, count, `FixedCrate:{crateId}`, nil, true))
end

-- Gives `count` of reward item `itemId`'s fixed prize (its most likely one) without the item ever being held. Never
-- yields.
function CrateService:OpenFixedItem(player: Player, itemId: string, count: number): { Reward }?
	local item = CrateConfig.Items[itemId]
	if not item or not self:CanOpenItem(itemId) or not PlayerProfile.IsLoaded(player) then
		return nil
	end
	if item.opener == "SkinTicket" then
		return (openSkinTickets(player, count, true))
	elseif item.opener == "Drops" then
		return (rollDrops(player, item.drops :: { CrateConfig.Drop }, count, `FixedItem:{itemId}`, nil, true))
	end
	return (openCoinRolls(player, itemId, count, true))
end

-- "Kind:id" of what OpenFixedCrate or OpenFixedItem would give right now, for the client to show before a buy.
function CrateService:FixedPrize(player: Player, id: string): string?
	local crate = CrateConfig.Crates[id]
	local item = CrateConfig.Items[id]
	local drops: { CrateConfig.Drop }? = if crate
		then crate.drops
		elseif item and item.opener == "Drops" then item.drops
		else nil
	if item and item.opener == "SkinTicket" then
		local skins = unownedPaidSkins(player)
		if #skins == 0 then
			return `Medals:{CrateConfig.SkinTicketFallbackMedals}`
		end
		drops = skins
	elseif item and item.opener then
		local card = RewardsConfig.PickCards[id]
		return `Medals:{fixedAmount(if card then card.Amounts else RewardsConfig.CoinGacha)}`
	end
	local drop = if drops then fixedDrop(player, drops) else nil
	if not drop then
		return nil
	end
	local amount = drop.amount or 1
	return if drop.kind == "Medals" or drop.kind == "Keys" then `{drop.kind}:{amount}` else `{drop.kind}:{drop.id}`
end

function CrateService:PublishFixedPrizes(player: Player)
	local restricted = PlayerProfile.IsLoaded(player) and not RandomItemPolicy.Cached(player)
	for _, id in FIXED_PRIZE_IDS do
		player:SetAttribute(FIXED_PRIZE_PREFIX .. id, if restricted then self:FixedPrize(player, id) else nil)
	end
end

function CrateService:SendMeters(player: Player)
	if not PlayerProfile.IsLoaded(player) then
		return
	end
	local meters = {}
	for crateId in CrateConfig.DupeMeter do
		meters[crateId] = meterOf(player, crateId)
	end
	DupeMeters:FireClient(player, { meters = meters })
end

-- Spends a full meter on `itemId`, an item from that crate the player does not have yet.
function CrateService:ClaimMeter(player: Player, crateId: string, itemId: string): string?
	local crate = CrateConfig.Crates[crateId]
	local goal = CrateConfig.DupeMeter[crateId]
	if not PlayerProfile.IsLoaded(player) then
		return "Try again"
	end
	if not crate or not goal then
		log:Warn("a client asked to claim the meter of %s, which has none; refused", tostring(crateId))
		return "Unknown crate"
	end
	if meterOf(player, crateId) < goal then
		return "The meter isn't full yet"
	end
	local pick: CrateConfig.Drop? = nil
	for _, drop in crate.drops do
		if drop.id == itemId then
			pick = drop
		end
	end
	-- A jackpot drop is a premium item at a tiny chance; picking it from a meter would make it a sure thing.
	if not pick or pick.jackpot or (pick.kind ~= "Skin" and pick.kind ~= "Explosion") then
		log:Warn("a client asked to claim %s from the %s meter, which it can't pay; refused", tostring(itemId), crateId)
		return "Pick something from this crate"
	end
	if Loader.InventoryService:Owns(player, pick.kind, pick.id) then
		return "You already have that"
	end
	-- The meter is emptied first so a failed grant can't be claimed twice.
	if Loader.DataManager:SetValue(player, `CrateDupeMeter.{crateId}`, 0) == nil then
		return "Try again"
	end
	if not Loader.InventoryService:GrantCosmetic(player, pick.kind, pick.id) then
		if Loader.DataManager:SetValue(player, `CrateDupeMeter.{crateId}`, goal) == nil then
			log:Error(
				"granting %s %s from the %s meter failed and so did restoring the meter; it is lost",
				pick.kind,
				pick.id,
				crateId
			)
		else
			log:Error("granting %s %s from the %s meter failed; the meter is restored", pick.kind, pick.id, crateId)
		end
		return "Try again"
	end
	local rewards: { Reward } = { { kind = pick.kind, id = pick.id, amount = 1 } }
	CrateResult:FireClient(player, { ok = true, crateId = crateId, rewards = rewards, rolls = rewards, meter = true })
	GameEvents.CollectionChanged:Fire(player)
	return nil
end

function CrateService:SendResult(player: Player, crateId: string, rewards: { Reward }, extra: { [string]: any }?)
	local payload: { [string]: any } = { ok = true, crateId = crateId, rewards = rewards, rolls = lastRolls[player] }
	lastRolls[player] = nil
	for key, value in extra or {} do
		payload[key] = value
	end
	CrateResult:FireClient(player, payload)
	if CrateConfig.DupeMeter[crateId] then
		self:SendMeters(player)
	end
	GameEvents.CollectionChanged:Fire(player)
	if crateId ~= CrateConfig.Starter.id then
		GameEvents.CrateOpened:Fire(player, crateId)
	end
end

function CrateService:OpenItem(player: Player, itemId: string, count: number): (boolean, string?)
	local item = CrateConfig.Items[itemId]
	if not item then
		log:Warn("asked to open unknown item %s; refused", tostring(itemId))
		return false, "UnknownItem"
	end
	if not self:CanOpenItem(itemId) then
		log:WarnOnce(
			itemId,
			"asked to open %s, which can't open yet (no opener or contents); shows Coming soon",
			itemId
		)
		return false, "ComingSoon"
	end
	if item.opener == "PickCard" then
		count = 1
	end
	local Inventory = Loader.InventoryService
	if Inventory:ItemCount(player, itemId) < count then
		return false, "NotOwned"
	end
	local keyCost = (item.keyCost or 0) * count
	if Inventory:Keys(player) < keyCost then
		return false, "NeedKeys"
	end
	if not Inventory:TakeItem(player, itemId, count) then
		return false, "NotOwned"
	end
	if not Inventory:TakeKeys(player, keyCost, `CrateOpen:{itemId}`) then
		if not Inventory:AddItem(player, itemId, count) then
			log:Error("taking keys to open %s failed and so did returning the item; the item is lost", itemId)
		end
		return false, "NeedKeys"
	end

	local rewards: { Reward }
	local unpicked: { number }? = nil
	local failed: number
	if item.opener == "SkinTicket" then
		rewards, failed = openSkinTickets(player, count)
	elseif item.opener == "Drops" then
		rewards, failed = rollDrops(player, item.drops :: { CrateConfig.Drop }, count, `Item:{itemId}`)
	else
		rewards, unpicked, failed = openCoinRolls(player, itemId, count)
	end
	if failed >= count then
		lastRolls[player] = nil
		local itemBack = Inventory:AddItem(player, itemId, count)
		local keysBack = keyCost <= 0 or Inventory:GrantOne(player, { kind = "Keys", amount = keyCost }, "CrateRefund")
		if not itemBack or not keysBack then
			log:Error("opening %s failed and so did returning the item or its %d keys; they are lost", itemId, keyCost)
		end
		return false, "GrantFailed"
	end
	self:SendResult(player, itemId, rewards, { unpicked = unpicked })
	return true, nil
end

-- Shows the starter rolls unless `player` has had them; true when they are on their way.
function CrateService:ShowStarterRolls(player: Player, delaySeconds: number?): boolean
	local starter = CrateConfig.Starter
	if Loader.DataManager:GetValue(player, "StarterRolled") ~= false then
		return false
	end
	task.delay(delaySeconds or starter.delaySeconds, function()
		if not player.Parent or Loader.DataManager:SetValue(player, "StarterRolled", true) == nil then
			return
		end
		local rewards: { Reward } = {}
		for _, weaponId in starter.weapons do
			addReward(rewards, "Weapon", weaponId, 1)
		end
		self:SendResult(player, starter.id, rewards, { count = #starter.weapons })
	end)
	return true
end

function CrateService:Init() end

function CrateService:Start()
	for id, crate in CrateConfig.Crates do
		checkContents("Crate", id, crate.drops)
	end
	for id, item in CrateConfig.Items do
		if item.opener == "Drops" then
			checkContents("Item", id, item.drops)
		end
	end
	checkReferences()
	GameEvents.CollectionChanged:Connect(function(player: Player)
		self:PublishFixedPrizes(player)
	end)
	RandomItemPolicy.Changed:Connect(function(player: Player)
		self:PublishFixedPrizes(player)
	end)
	PlayerProfile.OnLoaded(function(player: Player)
		task.spawn(function()
			RandomItemPolicy.IsAllowed(player)
			self:PublishFixedPrizes(player)
		end)
		self:SendMeters(player)
		for _, delay in RESEND_DELAYS do
			task.delay(delay, function()
				if player.Parent then
					self:SendMeters(player)
				end
			end)
		end
		if not Loader.FirstMatchService:OwnsStarterRolls(player) then
			self:ShowStarterRolls(player)
		end
	end)
	OpenCrate.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.crateId) ~= "string" or not PlayerProfile.IsLoaded(player) then
			return
		end
		local now = os.clock()
		if now - (lastOpen[player] or 0) < OPEN_GAP then
			CrateResult:FireClient(player, { ok = false, crateId = data.crateId, rewards = {}, reason = "TooFast" })
			return
		end
		lastOpen[player] = now
		local requested = if type(data.count) == "number" and data.count == data.count then math.floor(data.count) else 1
		local count = math.clamp(requested, 1, CrateConfig.MaxOpenPerRequest)
		local ok, reason
		if data.crateId == SupplyDropConfig.Id then
			ok, reason = Loader.SupplyDropService:Claim(player)
		elseif data.medals == true then
			ok, reason = self:OpenWithMedals(player, data.crateId, count)
		else
			ok, reason = self:OpenItem(player, data.crateId, count)
		end
		if not ok then
			CrateResult:FireClient(player, { ok = false, crateId = data.crateId, rewards = {}, reason = reason })
		end
	end)
	ClaimDupeMeter.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.crateId) ~= "string" or type(data.id) ~= "string" then
			return
		end
		local now = os.clock()
		if now - (lastOpen[player] or 0) < OPEN_GAP then
			return
		end
		lastOpen[player] = now
		local reason = self:ClaimMeter(player, data.crateId, data.id)
		self:SendMeters(player)
		if reason then
			Notify:FireClient(player, { text = reason, kind = "error" })
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastOpen[player] = nil
		lastRolls[player] = nil
	end)
end

return CrateService
