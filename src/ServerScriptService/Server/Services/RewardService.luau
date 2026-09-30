--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PlayerProfile = require(ServerScriptService.Modules.PlayerProfile)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)

local Notify = Packet("Notify")

export type Payout = {
	currency: number,
	xp: number,
}

type Ledger = {
	objectives: number,
	materials: number,
	crafts: number,
	stuns: number,
	secrets: number,
	-- Secrets this player had never found before; only these pay currency.
	newSecrets: number,
	escaped: boolean,
	caught: boolean,
	survivedUntil: number?,
}

local RewardService = {}

local log = Log.new("RewardService")
local ledgers: { [Player]: Ledger } = {}
local objectiveCurrency: { [string]: number } = {}
local teamObjectiveCurrency = 0
local teamObjectives = 0
local roundStartedAt = 0

for _, objective in RoundConfig.Objectives do
	objectiveCurrency[objective.id] = objective.currency
end

local function ledgerOf(player: Player): Ledger?
	return ledgers[player]
end

local function addStat(player: Player, stat: string, amount: number)
	if amount ~= 0 then
		Loader.DataManager:AdjustValue(player, `Stats.{stat}`, amount)
	end
end

function RewardService:_open(players: { Player })
	table.clear(ledgers)
	teamObjectiveCurrency = 0
	teamObjectives = 0
	roundStartedAt = TimerKit.Now()
	for _, player in players do
		ledgers[player] = {
			objectives = 0,
			materials = 0,
			crafts = 0,
			stuns = 0,
			secrets = 0,
			newSecrets = 0,
			escaped = false,
			caught = false,
			survivedUntil = nil,
		}
	end
end

-- Pays out and records one player's round. Called by RoundService as it ends the round, so the
-- result screen can show the payout it just granted.
function RewardService:Settle(player: Player, outcome: GameEvents.RoundOutcome, everyoneEscaped: boolean): Payout
	local ledger = ledgerOf(player)
	ledgers[player] = nil
	if not ledger or not player.Parent then
		return { currency = 0, xp = 0 }
	end

	local payouts = GameConfig.Payouts
	local survived = math.max(0, (ledger.survivedUntil or TimerKit.Now()) - roundStartedAt)
	local currency = teamObjectiveCurrency
		+ ledger.materials * payouts.MaterialCollected
		+ ledger.crafts * payouts.ItemCrafted
		+ ledger.stuns * payouts.JoeStunned
		+ ledger.newSecrets * payouts.Secret
		+ math.min(survived, payouts.SurvivalCapSeconds) * payouts.SurvivalPerSecond
	if ledger.escaped then
		currency += payouts.Escape
		if everyoneEscaped then
			currency *= payouts.TeamEscapeMultiplier
		end
	elseif outcome ~= "Escaped" then
		currency *= payouts.LossMultiplier
	end
	currency = math.floor(currency)

	local experience = GameConfig.Experience
	local xp = teamObjectives * experience.PerObjective
		+ ledger.secrets * experience.PerSecret
		+ math.floor(survived / 60 * experience.PerMinuteSurvived)
		+ (if ledger.escaped then experience.PerEscape else 0)

	if currency > 0 then
		Loader.CurrencyService:Grant(player, "Currency", currency, "Round")
	end
	local ClassService = Loader.ClassService
	if xp > 0 and ClassService then
		ClassService:AddXP(player, xp)
	end

	addStat(player, "MatchesPlayed", 1)
	addStat(player, "CurrencyEarned", currency)
	addStat(player, "TimeSurvived", math.floor(survived))
	addStat(player, "ObjectivesCompleted", ledger.objectives)
	addStat(player, "MaterialsCollected", ledger.materials)
	addStat(player, "ItemsCrafted", ledger.crafts)
	addStat(player, "JoeStuns", ledger.stuns)
	addStat(player, "SecretsFound", ledger.secrets)
	if ledger.escaped then
		addStat(player, "Escapes", 1)
		if RoundConfig.Scoring.EscapeCountsAsWin then
			addStat(player, "Wins", 1)
		end
	end
	if ledger.caught then
		addStat(player, "Caught", 1)
	end

	Notify:FireClient(player, { text = `+{currency} currency · +{xp} XP`, kind = "success" })
	log:Info("%s earned %d currency and %d xp (%s)", player.Name, currency, xp, outcome)
	return { currency = currency, xp = xp }
end

function RewardService:Init() end

function RewardService:Start()
	GameEvents.RoundStarted:Connect(function(_matchId: number, players: { Player })
		self:_open(players)
	end)

	GameEvents.ObjectiveCompleted:Connect(function(player: Player, objectiveId: string)
		teamObjectives += 1
		teamObjectiveCurrency += objectiveCurrency[objectiveId] or GameConfig.Payouts.Objective
		local ledger = ledgerOf(player)
		if ledger then
			ledger.objectives += 1
		end
	end)

	GameEvents.MaterialCollected:Connect(function(player: Player)
		local ledger = ledgerOf(player)
		if ledger then
			ledger.materials += 1
		end
	end)

	GameEvents.ObjectCrafted:Connect(function(player: Player)
		local ledger = ledgerOf(player)
		if ledger then
			ledger.crafts += 1
		end
	end)

	GameEvents.JoeStunned:Connect(function(player: Player?)
		local ledger = if player then ledgerOf(player) else nil
		if ledger then
			ledger.stuns += 1
		end
	end)

	GameEvents.SecretFound:Connect(function(player: Player, secretId: string)
		local ledger = ledgerOf(player)
		if not ledger then
			return
		end
		ledger.secrets += 1
		local data = PlayerProfile.Get(player)
		local known = data and type(data.SecretsFound) == "table" and data.SecretsFound[secretId] == true
		if data and not known then
			ledger.newSecrets += 1
			Loader.DataManager:SetValue(player, `SecretsFound.{secretId}`, true)
		end
	end)

	GameEvents.PlayerEscaped:Connect(function(player: Player)
		local ledger = ledgerOf(player)
		if ledger then
			ledger.escaped = true
			ledger.survivedUntil = TimerKit.Now()
		end
	end)

	GameEvents.PlayerCaught:Connect(function(player: Player)
		local ledger = ledgerOf(player)
		if ledger then
			ledger.caught = true
			ledger.survivedUntil = TimerKit.Now()
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		ledgers[player] = nil
	end)
end

return RewardService
