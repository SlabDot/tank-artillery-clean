--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local GameConfig = require("@game/ReplicatedStorage/Shared/Config/Core/GameConfig")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local MatchOffersConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/MatchOffersConfig")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local SubscriptionConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/SubscriptionConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")

local ClaimLevelReward = Packet("ClaimLevelReward")
local ClaimAllLevelRewards = Packet("ClaimAllLevelRewards")

local CLAIMED_KEY = "ClaimedLevelRewards"
local CLAIM_ALL_GAP = 0.5

export type Payout = {
	-- Medals, the only currency.
	currency: number,
	xp: number,
	accountXp: number,
	damage: number,
	kills: number,
	-- The multipliers that were applied, for the results screen.
	medalBoost: number?,
	xpBoost: number?,
}

type Ledger = {
	turns: number,
	damage: number,
	kills: number,
	shots: number,
	hits: number,
	died: boolean,
}

local RewardService = {}

local log = Log.new("RewardService")
local ledgers: { [Player]: Ledger } = {}
-- Each player's last match payout, for the results screen's 2x MEDALS offer (MatchOffersConfig.DoubleMedals).
local lastPayout: { [Player]: { medals: number, at: number, doubled: boolean } } = {}

-- Boosts apply once, at banking. Only the biggest of the purchased tier, VIP and the timed gift boost counts,
-- because multiplied together they reached 32x and made every medal price meaningless; Premium and friends add on top.
local function medalMultiplier(player: Player): number
	local best = 1
	local BoostService = Loader.BoostService
	if BoostService then
		best = math.max(best, BoostService:GetMultiplier(player, "CurrencyBoost"))
	end
	local MonetizationService = Loader.MonetizationService
	if MonetizationService then
		best = math.max(best, MonetizationService:GetGamepassCurrencyMult(player))
	end
	local InventoryService = Loader.InventoryService
	if InventoryService then
		best = math.max(best, InventoryService:CoinBoostMultiplier(player))
	end
	local PremiumPerksService = Loader.PremiumPerksService
	if PremiumPerksService then
		best *= PremiumPerksService:GetMultiplier(player)
	end
	local FriendBoostService = Loader.FriendBoostService
	return if FriendBoostService then best * FriendBoostService:GetMultiplier(player) else best
end

local function medalsFor(ledger: Ledger, left: boolean, won: boolean): number
	local medals = 0
	for _, row in GameConfig.Payouts.ByTurns do
		if ledger.turns >= row.turns then
			medals = math.max(medals, row.medals)
		end
	end
	if won then
		medals += GameConfig.Payouts.WinBonus
	end
	local payouts = GameConfig.Payouts
	local earned = math.floor(ledger.damage / payouts.DamagePerMedal) + ledger.kills * payouts.PerKill
	medals += math.min(earned, payouts.PerformanceCap)
	return if left then math.floor(medals * GameConfig.Payouts.LeftMultiplier) else medals
end

local function classXpMultiplier(player: Player): number
	local BoostService = Loader.BoostService
	return if BoostService then BoostService:GetMultiplier(player, "XPBoost") else 1
end

local function accountXpFor(ledger: Ledger, won: boolean, left: boolean): number
	local config = GameConfig.AccountXp
	local xp = config.Participation
		+ math.min(ledger.damage, config.DamageCap) * config.PerDamage
		+ ledger.kills * config.PerKill
		+ (if won then config.Win else 0)
	if left then
		xp *= config.LeftMultiplier
	end
	return math.floor(xp)
end

local function grantAccountXp(player: Player, amount: number)
	if amount <= 0 then
		return
	end
	local before = PlayerLevel.FromXp(tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0)
	if Loader.DataManager:AdjustValue(player, "Xp", amount) == nil then
		log:Warn("saving %d account XP failed; the XP is lost", amount)
		return
	end
	local after = PlayerLevel.FromXp(tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0)
	-- Level rewards wait in the Level Rewards panel until claimed (claimLevel).
	for level = before + 1, after do
		GameEvents.AccountLevelUp:Fire(player, level)
	end
end

-- A member's Club crate, opened into the usual reveal. An account that may not open paid random items gets the
-- crate's fixed prize instead (CrateService:OpenFixedCrate), which the road names beforehand.
local function openClubCrate(player: Player, crateId: string, level: number)
	local Crates = Loader.CrateService
	local rewards = if RandomItemPolicy.IsAllowed(player)
		then Crates:OpenPaid(player, crateId, 1)
		else Crates:OpenFixedCrate(player, crateId, 1)
	if rewards then
		Crates:SendResult(player, crateId, rewards, { count = 1 })
	else
		log:Error("Club road crate %s for level %d did not open; not paid", crateId, level)
	end
end

-- Pays one reached level's reward once; false when it is not reached, has nothing to pay, or was paid already.
local function claimLevel(player: Player, level: number): boolean
	local reward = RewardsConfig.LevelRewards[level]
	local grants: { RewardsConfig.Grant } = (reward and reward.grants) or {}
	local data = Loader.DataManager
	local claimed = data:GetValue(player, CLAIMED_KEY)
	local reached = PlayerLevel.FromXp(tonumber(data:GetValue(player, "Xp")) or 0)
	-- Tank Club members get every free level reward several times over, in the same single grant, and a Club
	-- level also opens a paid crate, which makes even a level with nothing else to pay claimable for them.
	local Club = Loader.SubscriptionService
	local member = Club ~= nil and Club:IsMember(player)
	local crateId = if member then SubscriptionConfig.RoadCrate(level) else nil
	if (#grants == 0 and not crateId) or type(claimed) ~= "table" or claimed[tostring(level)] or level > reached then
		return false
	end
	local times = if member then SubscriptionConfig.LevelRewardTimes else 1
	local paid = grants
	local fixedItems: { { id: string, count: number } } = {}
	if times > 1 then
		-- The Club's extra copy of an item (a crate, a wheel spin) is a random item paid for with Robux, so an account
		-- that may not get paid random items gets that copy's fixed prize instead (paid below).
		local randomAllowed = RandomItemPolicy.IsAllowed(player)
		paid = {}
		for _, grant in grants do
			local scaled: RewardsConfig.Grant = table.clone(grant)
			if grant.kind == "Item" and grant.id and not randomAllowed then
				table.insert(fixedItems, { id = grant.id, count = grant.amount * (times - 1) })
			else
				scaled.amount *= times
			end
			table.insert(paid, scaled)
		end
	end
	-- Marked before granting, so a second request racing this one can never pay twice.
	data:SetValue(player, `{CLAIMED_KEY}.{level}`, true)
	if #paid > 0 then
		local granted = Loader.InventoryService:Grant(player, paid, `Level:{level}`)
		if not granted then
			data:SetValue(player, `{CLAIMED_KEY}.{level}`, nil)
			return false
		end
		if #granted < #paid then
			log:Error("level %d reward paid %d of %d grants; the rest is lost", level, #granted, #paid)
		end
	end
	local Crates = Loader.CrateService
	for _, fixed in fixedItems do
		local rewards = Crates:OpenFixedItem(player, fixed.id, fixed.count)
		if rewards then
			Crates:SendResult(player, fixed.id, rewards, { count = fixed.count })
		else
			log:Error("level %d Club copy of %s did not open; not paid", level, fixed.id)
		end
	end
	if crateId then
		openClubCrate(player, crateId, level)
	end
	return true
end

local function claimAll(player: Player): number
	local reached = PlayerLevel.FromXp(tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0)
	local count = 0
	for level = 2, reached do
		if claimLevel(player, level) then
			count += 1
		end
	end
	return count
end

local function addStat(player: Player, stat: string, amount: number)
	if amount ~= 0 then
		Loader.DataManager:AdjustValue(player, `Stats.{stat}`, amount)
	end
end

-- Account XP from outside a match (an admin command), with the usual level-ups.
function RewardService:GrantXp(player: Player, amount: number)
	grantAccountXp(player, amount)
end

-- Tops account XP up to the start of `level`, for a guide that needs that level's road reward to exist.
function RewardService:RaiseToLevel(player: Player, level: number)
	local xp = tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0
	grantAccountXp(player, PlayerLevel.XpToReach(level) - xp)
end

-- Pays one reached level's reward, as a claim from the Level Rewards road would; false when it can't.
function RewardService:ClaimLevel(player: Player, level: number): boolean
	return claimLevel(player, level)
end

-- Only this match's players: other matches on the server are still running and keep their ledgers.
function RewardService:_open(players: { Player })
	for _, player in players do
		ledgers[player] = { turns = 0, damage = 0, kills = 0, shots = 0, hits = 0, died = false }
	end
end

-- Pays out and records one player's round. Called by RoundService as it ends the round, so the
-- result screen can show the payout it just granted.
function RewardService:Settle(
	player: Player,
	outcome: GameEvents.RoundOutcome,
	winner: Player?,
	teamWon: boolean?
): Payout
	local ledger = ledgers[player]
	ledgers[player] = nil
	if not ledger or not player.Parent then
		return { currency = 0, xp = 0, accountXp = 0, damage = 0, kills = 0 }
	end

	local won = if teamWon ~= nil then teamWon else winner == player
	local left = Loader.RoundService:GetStatus(player) == "Left"
	local currency = if outcome == "Abandoned" then 0 else medalsFor(ledger, left, won)
	local medalBoost = medalMultiplier(player)
	currency = math.floor(currency * medalBoost)

	local experience = GameConfig.Experience
	local xp = if outcome == "Abandoned" then 0 else experience.PerRound
		+ ledger.kills * experience.PerKill
		+ (if won then experience.PerWin else 0)
	xp = math.floor(xp * classXpMultiplier(player))
	local accountXp = if outcome == "Abandoned" then 0 else accountXpFor(ledger, won, left)
	local xpBoost = Loader.InventoryService:XpBoostMultiplier(player)
	accountXp = math.floor(accountXp * xpBoost)

	local paid = currency <= 0 or Loader.CurrencyService:Grant(player, "Medals", currency, "Round")
	if not paid then
		log:Error("paying %d match Medals (%s) failed; not paid", currency, tostring(outcome))
	end
	-- The 2x MEDALS offer doubles only Medals that were actually banked.
	lastPayout[player] = { medals = if paid then currency else 0, at = os.clock(), doubled = false }
	local ClassService = Loader.ClassService
	if xp > 0 and ClassService then
		ClassService:AddXP(player, xp)
	end
	grantAccountXp(player, accountXp)

	if outcome ~= "Abandoned" then
		addStat(player, "MatchesPlayed", 1)
		addStat(player, "DamageDealt", math.floor(ledger.damage))
		addStat(player, "Kills", ledger.kills)
		addStat(player, "ShotsFired", ledger.shots)
		addStat(player, "ShotsHit", ledger.hits)
		addStat(player, "MedalsEarned", currency)
		if ledger.died then
			addStat(player, "Deaths", 1)
		end
		if won then
			addStat(player, "Wins", 1)
		end
	end

	log:Info("%s earned %d medals, %d xp, %d tank xp (%s)", player.Name, currency, accountXp, xp, outcome)
	return {
		currency = currency,
		xp = xp,
		accountXp = accountXp,
		damage = math.floor(ledger.damage),
		kills = ledger.kills,
		medalBoost = medalBoost,
		xpBoost = xpBoost,
	}
end

-- Whether the 2x MEDALS offer may be opened now: a big enough payout, recent, not yet doubled.
-- The multiplier on a player's match Medals right now (boosts, VIP, Premium, friends).
function RewardService:MedalMultiplier(player: Player): number
	return medalMultiplier(player)
end

function RewardService:CanDouble(player: Player): boolean
	local payout = lastPayout[player]
	local offer = MatchOffersConfig.DoubleMedals
	return payout ~= nil
		and not payout.doubled
		and payout.medals >= offer.MinMedals
		and os.clock() - payout.at <= offer.WindowSeconds
end

-- Pays the last match's Medals again; false when there is nothing left to double. No time check: a purchase
-- whose prompt opened in time still pays.
function RewardService:DoublePayout(player: Player): boolean
	local payout = lastPayout[player]
	if not payout or payout.doubled or payout.medals <= 0 then
		return false
	end
	payout.doubled = true
	if not Loader.CurrencyService:Grant(player, "Medals", payout.medals, "DoubleMedals") then
		log:Error("paying the doubled %d Medals failed; the offer is left unused", payout.medals)
		payout.doubled = false
		return false
	end
	return true
end

local function checkRoad()
	for level, reward in RewardsConfig.LevelRewards do
		for _, grant in reward.grants or {} do
			if grant.kind == "Item" and not (grant.id and CrateConfig.Items[grant.id]) then
				log:Error("LevelRewards[%d] grants unknown item %s", level, tostring(grant.id))
			end
		end
	end
	for _, crateId in SubscriptionConfig.RoadCrates do
		local crate = CrateConfig.Crates[crateId]
		if not crate or not crate.enabled then
			log:Error("SubscriptionConfig.RoadCrates names %s, which is not an enabled crate", crateId)
		end
	end
end

function RewardService:Init() end

function RewardService:Start()
	checkRoad()
	-- Claims are actions: every one is validated by claimLevel (reached, has grants, not yet claimed), so none is
	-- dropped by a rate limit and a repeat can never pay twice.
	ClaimLevelReward.OnServerEvent:Connect(function(player: Player, data: any)
		local level = if type(data) == "table" then tonumber(data.level) else nil
		if not level or level ~= math.floor(level) or not RewardsConfig.LevelRewards[level] then
			local raw = if type(data) == "table" then data.level else data
			log:Warn("a client claimed unknown level reward %s; refused", string.sub(tostring(raw), 1, 32))
			return
		end
		-- No toast: the reveal and the coins flying to the counter already show the claim.
		if not claimLevel(player, level) and player:GetAttribute("DataLoaded") == true then
			local reached = PlayerLevel.FromXp(tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0)
			if level > reached then
				log:Warn("a client claimed the level %d reward before reaching it; refused", level)
			else
				log:Debug("%s's level %d claim was refused (already claimed or nothing to pay)", player.Name, level)
			end
		end
	end)
	-- Each claim-all walks every reached level, so a flood of them is cut off; one press claims everything anyway.
	PacketGuard.connect(ClaimAllLevelRewards, "ClaimAllLevelRewards", CLAIM_ALL_GAP, function(player: Player)
		claimAll(player)
	end)

	GameEvents.RoundStarted:Connect(function(_matchId: number, players: { Player })
		self:_open(players)
	end)

	GameEvents.TurnStarted:Connect(function(player: Player)
		local ledger = ledgers[player]
		if ledger then
			ledger.turns += 1
		end
	end)

	GameEvents.ShotFired:Connect(function(player: Player)
		local ledger = ledgers[player]
		if ledger then
			ledger.shots += 1
		end
	end)

	GameEvents.TankDamaged:Connect(function(victim: Player, attacker: Player?, amount: number)
		local RoundService = Loader.RoundService
		if attacker and RoundService and RoundService:AreTeammates(attacker, victim) then
			return
		end
		local ledger = if attacker and attacker ~= victim then ledgers[attacker] else nil
		if ledger then
			ledger.damage += amount
			ledger.hits += 1
		end
	end)

	GameEvents.TankDestroyed:Connect(function(victim: Player, killer: Player?)
		local victimLedger = ledgers[victim]
		if victimLedger then
			victimLedger.died = true
		end
		local killerLedger = if killer then ledgers[killer] else nil
		if killerLedger then
			killerLedger.kills += 1
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		ledgers[player] = nil
		lastPayout[player] = nil
	end)
end

return RewardService
