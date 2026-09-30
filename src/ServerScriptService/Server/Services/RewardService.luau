--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)

local Notify = Packet("Notify")

export type Payout = {
	currency: number,
	xp: number,
	accountXp: number,
	damage: number,
	kills: number,
}

type Ledger = {
	damage: number,
	kills: number,
	shots: number,
	hits: number,
	died: boolean,
}

local RewardService = {}

local log = Log.new("RewardService")
local ledgers: { [Player]: Ledger } = {}

-- Boosts apply once, at banking, and multiply: purchased tier x VIP x friends x timed gift boost.
local function coinMultiplier(player: Player): number
	local multiplier = 1
	local BoostService = Loader.BoostService
	if BoostService then
		multiplier *= BoostService:GetMultiplier(player, "CurrencyBoost")
	end
	local MonetizationService = Loader.MonetizationService
	if MonetizationService then
		multiplier *= MonetizationService:GetGamepassCurrencyMult(player)
	end
	local FriendBoostService = Loader.FriendBoostService
	if FriendBoostService then
		multiplier *= FriendBoostService:GetMultiplier(player)
	end
	local InventoryService = Loader.InventoryService
	if InventoryService then
		multiplier *= InventoryService:CoinBoostMultiplier(player)
	end
	return multiplier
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
	Loader.DataManager:AdjustValue(player, "Xp", amount)
	local after = PlayerLevel.FromXp(tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0)
	for level = before + 1, after do
		local grants = RewardsConfig.LevelRewards[level]
		if grants and Loader.InventoryService then
			Loader.InventoryService:Grant(player, grants, `Level:{level}`)
		end
	end
	if after > before then
		Notify:FireClient(player, { text = `Level up! You are now level {after}`, kind = "success" })
	end
end

local function addStat(player: Player, stat: string, amount: number)
	if amount ~= 0 then
		Loader.DataManager:AdjustValue(player, `Stats.{stat}`, amount)
	end
end

function RewardService:_open(players: { Player })
	table.clear(ledgers)
	for _, player in players do
		ledgers[player] = { damage = 0, kills = 0, shots = 0, hits = 0, died = false }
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
	local payouts = GameConfig.Payouts
	local currency = payouts.Participation
		+ math.min(ledger.damage, payouts.DamageCap) * payouts.PerDamage
		+ ledger.kills * payouts.PerKill
		+ (if won then payouts.Win else 0)
	if left then
		currency *= payouts.LeftMultiplier
	end
	if outcome == "Abandoned" then
		currency = 0
	end
	currency = math.floor(currency * coinMultiplier(player))

	local experience = GameConfig.Experience
	local xp = if outcome == "Abandoned" then 0 else experience.PerRound
		+ ledger.kills * experience.PerKill
		+ (if won then experience.PerWin else 0)
	xp = math.floor(xp * classXpMultiplier(player))
	local accountXp = if outcome == "Abandoned" then 0 else accountXpFor(ledger, won, left)

	if currency > 0 then
		Loader.CurrencyService:Grant(player, "Currency", currency, "Round")
	end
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
		addStat(player, "CurrencyEarned", currency)
		if ledger.died then
			addStat(player, "Deaths", 1)
		end
		if won then
			addStat(player, "Wins", 1)
		end
	end

	Notify:FireClient(player, { text = `+{currency} coins · +{accountXp} XP · +{xp} tank XP`, kind = "success" })
	log:Info("%s earned %d coins, %d xp, %d tank xp (%s)", player.Name, currency, accountXp, xp, outcome)
	return {
		currency = currency,
		xp = xp,
		accountXp = accountXp,
		damage = math.floor(ledger.damage),
		kills = ledger.kills,
	}
end

function RewardService:Init() end

function RewardService:Start()
	GameEvents.RoundStarted:Connect(function(_matchId: number, players: { Player })
		self:_open(players)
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
	end)
end

return RewardService
