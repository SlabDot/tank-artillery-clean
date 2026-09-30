--!strict
-- Server-side gameplay signal bus: systems fire, quests/progression/stats/analytics connect.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Packages.Signal)

export type JoeState = "Idle" | "Routine" | "Suspicious" | "Chase" | "Search" | "Stunned" | "Away"
export type RoundPhase = "Lobby" | "Countdown" | "Active" | "Ending"
export type RoundOutcome = "Escaped" | "Caught" | "TimeUp"
export type NoiseKind = "Footstep" | "Sprint" | "Door" | "Drop" | "Throw" | "Break" | "Craft" | "Scripted"
export type MaterialRarity = "Common" | "Uncommon" | "Rare" | "Secret"
export type ClassId = "Scavenger" | "Runner" | "Ghost" | "Tinkerer" | "Medic" | "Scout"
export type StunCause = "Sabotage" | "Trap" | "Item"

export type Connection = Signal.Connection

export type Event<T...> = {
	Fire: (self: Event<T...>, T...) -> (),
	Connect: (self: Event<T...>, fn: (T...) -> ()) -> Connection,
	Once: (self: Event<T...>, fn: (T...) -> ()) -> (),
}

export type GameEvents = {
	RoundStarted: Event<(number, { Player })>,
	RoundEnded: Event<(number, RoundOutcome, number)>,
	PlayerJoinedRound: Event<(Player, number)>,
	PlayerSpotted: Event<(Player, Vector3)>,
	ChaseStarted: Event<(Player)>,
	ChaseEnded: Event<(Player, number)>,
	NoiseEmitted: Event<(Player?, NoiseKind, Vector3, number)>,
	DoorOpened: Event<(Player?, string)>,
	ObjectCrafted: Event<(Player, string)>,
	ObjectUsed: Event<(Player, string, string?)>,
	MaterialCollected: Event<(Player, string, MaterialRarity)>,
	RecipeDiscovered: Event<(Player, string)>,
	ObjectiveCompleted: Event<(Player, string, number)>,
	SecretFound: Event<(Player, string)>,
	PlayerHidden: Event<(Player, string, boolean)>,
	PlayerDowned: Event<(Player)>,
	PlayerRevived: Event<(Player, Player)>,
	PlayerEscaped: Event<(Player, number)>,
	PlayerGrabbed: Event<(Player, number, number)>,
	PlayerCaught: Event<(Player, number)>,
	JoeStateChanged: Event<(JoeState, JoeState)>,
	JoeStunned: Event<(Player?, StunCause, number)>,
	JoeDeparted: Event<(number)>,
	JoeReturned: Event<()>,
	CurrencyEarned: Event<(Player, number, string)>,
	ClassEquipped: Event<(Player, ClassId)>,
	ClassUnlocked: Event<(Player, ClassId)>,
	ClassXP: Event<(Player, ClassId, number)>,
	ClassLevelUp: Event<(Player, ClassId, number)>,
	RankChanged: Event<(Player, number, number)>,
	QuestCompleted: Event<(Player, number)>,
	ShopPurchase: Event<(Player, string, number)>,
}

local function event(): any
	return Signal.new()
end

local GameEvents: GameEvents = {
	RoundStarted = event(),
	RoundEnded = event(),
	PlayerJoinedRound = event(),
	PlayerSpotted = event(),
	ChaseStarted = event(),
	ChaseEnded = event(),
	NoiseEmitted = event(),
	DoorOpened = event(),
	ObjectCrafted = event(),
	ObjectUsed = event(),
	MaterialCollected = event(),
	RecipeDiscovered = event(),
	ObjectiveCompleted = event(),
	SecretFound = event(),
	PlayerHidden = event(),
	PlayerDowned = event(),
	PlayerRevived = event(),
	PlayerEscaped = event(),
	PlayerGrabbed = event(),
	PlayerCaught = event(),
	JoeStateChanged = event(),
	JoeStunned = event(),
	JoeDeparted = event(),
	JoeReturned = event(),
	CurrencyEarned = event(),
	ClassEquipped = event(),
	ClassUnlocked = event(),
	ClassXP = event(),
	ClassLevelUp = event(),
	RankChanged = event(),
	QuestCompleted = event(),
	ShopPurchase = event(),
}

return GameEvents
