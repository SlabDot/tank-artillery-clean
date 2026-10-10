--!strict
-- Server-side gameplay signal bus: systems fire, quests/progression/stats/analytics connect.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Packages.Signal)

export type RoundPhase = "Lobby" | "Countdown" | "Active" | "Ending"
export type RoundOutcome = "Won" | "Draw" | "Abandoned"
export type ClassId = "Standard" | "Heavy" | "Scout" | "Sapper" | "Marksman"

export type Connection = Signal.Connection

export type Event<T...> = {
	Fire: (self: Event<T...>, T...) -> (),
	Connect: (self: Event<T...>, fn: (T...) -> ()) -> Connection,
	Once: (self: Event<T...>, fn: (T...) -> ()) -> (),
}

export type GameEvents = {
	RoundStarted: Event<(number, { Player })>,
	RoundEnded: Event<(number, RoundOutcome, Player?)>,
	TeamRoundEnded: Event<(number, number?)>,
	PlayerJoinedRound: Event<(Player, number)>,
	TurnStarted: Event<(Player, number)>,
	ShotFired: Event<(Player, string)>,
	-- The victim of TankDamaged and TankDestroyed may be a bot's stand-in (RoundService.BotProxy: UserId, Name,
	-- DisplayName); the attacker is only ever a Player.
	TankDamaged: Event<(Player, Player?, number)>,
	-- Attacker, weapon id, damage: only hits on an enemy tank (a player or a queue-fill bot), never self or teammate.
	WeaponDamage: Event<(Player, string, number)>,
	TankDestroyed: Event<(Player, Player?)>,
	CurrencyEarned: Event<(Player, number, string)>,
	ClassEquipped: Event<(Player, ClassId)>,
	ClassUnlocked: Event<(Player, ClassId)>,
	ClassXP: Event<(Player, ClassId, number)>,
	ClassLevelUp: Event<(Player, ClassId, number)>,
	RankChanged: Event<(Player, number, number)>,
	QuestCompleted: Event<(Player, number)>,
	ShopPurchase: Event<(Player, string, number)>,
	-- Every hit on a tank, bots included, by user id: victim, attacker (nil for self or teammate hits), damage,
	-- whether it destroyed the tank.
	TankHit: Event<(number, number?, number, boolean)>,
}

local function event(): any
	return Signal.new()
end

local GameEvents: GameEvents = {
	RoundStarted = event(),
	RoundEnded = event(),
	TeamRoundEnded = event(),
	PlayerJoinedRound = event(),
	TurnStarted = event(),
	ShotFired = event(),
	TankDamaged = event(),
	WeaponDamage = event(),
	TankDestroyed = event(),
	CurrencyEarned = event(),
	ClassEquipped = event(),
	ClassUnlocked = event(),
	ClassXP = event(),
	ClassLevelUp = event(),
	RankChanged = event(),
	QuestCompleted = event(),
	ShopPurchase = event(),
	TankHit = event(),
}

return GameEvents
