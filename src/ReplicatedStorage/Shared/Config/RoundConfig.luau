--!strict

export type Phase = "Lobby" | "Countdown" | "Active" | "Ending"
export type ModeId = "FFA" | "Teams"
export type Mode = {
	id: ModeId,
	name: string,
	minPlayers: number,
	maxPlayers: number,
	teamSize: number,
}

local RoundConfig = {}

RoundConfig.Modes = {
	FFA = { id = "FFA", name = "Free for all", minPlayers = 2, maxPlayers = 4, teamSize = 0 },
	Teams = { id = "Teams", name = "2v2", minPlayers = 4, maxPlayers = 4, teamSize = 2 },
} :: { [ModeId]: Mode }
RoundConfig.ModeOrder = { "FFA", "Teams" } :: { ModeId }
RoundConfig.DefaultMode = "FFA" :: ModeId

RoundConfig.Party = {
	MinPlayers = 2,
	MaxPlayers = 4,
	-- Seconds the queue waits for MaxPlayers once MinPlayers are ready before starting anyway.
	FillSeconds = 20,
	AllowSolo = true,
	-- Seconds a lone player waits in the queue before a solo practice round starts.
	SoloFallbackSeconds = 3,
}

RoundConfig.Phases = {
	Countdown = 5,
	Ending = 12,
	LobbyCooldown = 10,
}

RoundConfig.Turn = {
	Seconds = 30,
	-- Pause after a blast settles before the next turn starts.
	ResolveSeconds = 1.2,
	-- Turns per player before the round is called by remaining health.
	MaxRoundsPerPlayer = 12,
	-- A player who lets this many turns time out in a row is dropped from the round.
	MaxIdleTurns = 3,
}

RoundConfig.Scoring = {
	-- Tie-break when the turn limit is reached: most health wins.
	TurnLimitWinnerByHealth = true,
}

return RoundConfig
