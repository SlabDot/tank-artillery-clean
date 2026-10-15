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

-- A player who leaves a team match mid-round leaves a bot driving their tank, named with StandInSuffix, so their team
-- is not a tank down; in a free-for-all or a duel (or with StandInBots off) their tank just leaves the field.
-- A custom game (a room or a challenge with friends) pays and counts a win like a real match only for a player who
-- played it out: MinTurns turns of their own in a round that lasted MinSeconds, so quick join-kill-leave games
-- farm nothing. Everyone else is paid as practice.
RoundConfig.CustomWins = {
	MinTurns = 3,
	MinSeconds = 150,
}

RoundConfig.Leavers = {
	StandInBots = true,
	StandInSuffix = " (BOT)",
}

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
	MaxRoundsPerPlayer = 30,
	-- A player who lets this many turns time out in a row is dropped from the round.
	MaxIdleTurns = 3,
}

-- Team turns: in team modes a turn is the whole side's. Every tank on it aims and drives at once and locks in its
-- shot; once all are locked in (or Seconds run out, when anyone not locked in skips) the shots fire one at a time in
-- lock-in order: each waits until the shot before it has landed and settled, plus ShotPause, so every shot is watched
-- on its own and lands on the craters the earlier ones made.
RoundConfig.TeamTurns = {
	Enabled = true,
	Seconds = 45,
	ShotPause = 1,
}

-- Long matches get boring: from the start of round `Round` (every living tank has had that many turns minus one) every
-- tank's armor is gone for good and every hit deals DamageMul times its damage, so the match ends soon. The first
-- match, solo training and the test range never get it. From RampRound on, damage keeps rising by RampPerRound every
-- round (players are told each time), so a long match ends in the fight rather than being called by health at
-- MaxRoundsPerPlayer.
RoundConfig.SuddenDeath = {
	Round = 9,
	DamageMul = 1.5,
	StripArmor = true,
	RampRound = 25,
	RampPerRound = 0.5,
}

-- In team modes a hit on a teammate deals DamageMul of its damage. A player whose hits on teammates add up to
-- WarnDamage in one match is warned; at PunishDamage, or TeamKills teammates destroyed, their shots stop hurting
-- teammates for the rest of the match and what a teammate would have taken hits the shooter's own tank instead.
RoundConfig.FriendlyFire = {
	DamageMul = 0.5,
	WarnDamage = 50,
	PunishDamage = 100,
	TeamKills = 2,
}

RoundConfig.Scoring = {
	-- Tie-break when the turn limit is reached: most health wins.
	TurnLimitWinnerByHealth = true,
}

return RoundConfig
