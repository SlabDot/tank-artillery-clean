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
	-- A match's record is gone (after its results, or a countdown that fell through): match id.
	MatchClosed: Event<(number)>,
	TeamRoundEnded: Event<(number, number?)>,
	PlayerJoinedRound: Event<(Player, number)>,
	TurnStarted: Event<(Player, number)>,
	ShotFired: Event<(Player, string)>,
	-- A player (or a party's leader, for the whole party) joined a match queue.
	QueueJoined: Event<(Player)>,
	-- A player left a match queue: player, why ("Matched", "Cancelled", "LeftZone", "PartyChanged", "Disconnected",
	-- "Closed", "SwitchedMode"), seconds they had waited.
	QueueLeft: Event<(Player, string, number)>,
	-- A player left a round still alive: player, why ("Quit", "Idle", "Disconnected").
	PlayerLeftRound: Event<(Player, string)>,
	-- A match was formed with this player in it (on a lobby, just before the teleport).
	MatchFound: Event<(Player)>,
	PlayAgainPressed: Event<(Player)>,
	-- Crates or items opened (any way but the starter rolls): player, crate or item id.
	CrateOpened: Event<(Player, string)>,
	-- A weapon reached a new level, with XP or Robux: player, weapon id, level.
	WeaponUpgraded: Event<(Player, string, number)>,
	-- A max-level weapon gained a star: player, weapon id, stars.
	WeaponAscended: Event<(Player, string, number)>,
	-- Anything that counts toward the collection level changed (an item won, a star, a mastery tier): player.
	CollectionChanged: Event<(Player)>,
	-- A quest's reward was claimed: player, quest id.
	QuestClaimed: Event<(Player, string)>,
	-- The daily reward was ready when the player joined.
	DailyRewardOffered: Event<(Player)>,
	-- The daily reward was claimed: player, day.
	DailyRewardClaimed: Event<(Player, number)>,
	-- The victim of TankDamaged and TankDestroyed may be a bot's stand-in (RoundService.BotProxy: UserId, Name,
	-- DisplayName); the attacker is only ever a Player.
	TankDamaged: Event<(Player, Player?, number)>,
	-- Attacker, weapon id, damage, whether the hit destroyed the tank: only hits on an enemy tank (a player or a
	-- queue-fill bot), never self or teammate.
	WeaponDamage: Event<(Player, string, number, boolean)>,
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
	-- The account level a player just reached (once per level crossed).
	AccountLevelUp: Event<(Player, number)>,
}

local function event(): any
	return Signal.new()
end

local GameEvents: GameEvents = {
	RoundStarted = event(),
	RoundEnded = event(),
	MatchClosed = event(),
	TeamRoundEnded = event(),
	PlayerJoinedRound = event(),
	TurnStarted = event(),
	ShotFired = event(),
	QueueJoined = event(),
	QueueLeft = event(),
	PlayerLeftRound = event(),
	MatchFound = event(),
	PlayAgainPressed = event(),
	CrateOpened = event(),
	WeaponUpgraded = event(),
	WeaponAscended = event(),
	CollectionChanged = event(),
	QuestClaimed = event(),
	DailyRewardOffered = event(),
	DailyRewardClaimed = event(),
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
	AccountLevelUp = event(),
}

return GameEvents
