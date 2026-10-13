--!strict

export type Phase = "Lobby" | "Countdown" | "Active" | "Ending"
export type ModeId = "FFA" | "Duel" | "Beginner" | "Teams" | "Teams3" | "Teams4" | "Teams5"
export type Mode = {
	id: ModeId,
	name: string,
	minPlayers: number,
	maxPlayers: number,
	teamSize: number,
	maxLevel: number?,
	comingSoon: boolean?,
}

local RoundConfig = {}

RoundConfig.Modes = {
	FFA = { id = "FFA", name = "Free for all", minPlayers = 2, maxPlayers = 4, teamSize = 0 },
	Duel = { id = "Duel", name = "1v1", minPlayers = 2, maxPlayers = 2, teamSize = 0 },
	-- A 2v2 queue only players at or below maxLevel can join.
	Beginner = { id = "Beginner", name = "Beginner 2v2", minPlayers = 4, maxPlayers = 4, teamSize = 2, maxLevel = 10 },
	Teams = { id = "Teams", name = "2v2", minPlayers = 4, maxPlayers = 4, teamSize = 2 },
	Teams3 = { id = "Teams3", name = "3v3", minPlayers = 6, maxPlayers = 6, teamSize = 3 },
	Teams4 = { id = "Teams4", name = "4v4", minPlayers = 8, maxPlayers = 8, teamSize = 4 },
	-- Shown on the Play menu but locked: nobody can queue or host it yet.
	Teams5 = { id = "Teams5", name = "5v5", minPlayers = 10, maxPlayers = 10, teamSize = 5, comingSoon = true },
} :: { [ModeId]: Mode }
RoundConfig.ModeOrder = { "FFA", "Duel", "Beginner", "Teams", "Teams3", "Teams4", "Teams5" } :: { ModeId }
RoundConfig.DefaultMode = "FFA" :: ModeId

-- Weapon upgrades are switched off for everyone in a Beginner match, or in any match with a player below this account
-- level, so new players never face upgraded damage.
RoundConfig.WeaponLevelCapBelowLevel = 10

RoundConfig.Phases = {
	Countdown = 7,
	Ending = 5,
	-- After Ending the result screen offers LOBBY and PLAY AGAIN and waits this much longer for a choice; the round
	-- closes as soon as everyone has chosen.
	EndingChoice = 90,
	LobbyCooldown = 10,
}

RoundConfig.Turn = {
	Seconds = 30,
	-- Every tank's first turn is shorter: the pre-game already let it get into position.
	FirstTurnSeconds = 25,
	-- A player's turn against bots only (practice duels, Daily Challenges, the Campaign), where nobody waits on them.
	PracticeSeconds = 150,
	-- Your own turn shows a HURRY UP! callout at these seconds left.
	HurryAt = { 60, 15 },
	-- After the Versus intro, every tank may drive (not aim or fire) for this long before turn 1.
	PreGameSeconds = 6,
	-- Pause after a blast settles before the next turn starts.
	ResolveSeconds = 1.2,
	-- Extra pause after the shot that settles the round, so everyone sees the death explosion before the results.
	FinalBlowSeconds = 2.5,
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
