--!strict
-- Read only when RunService:IsStudio(); live servers ignore all of this.
-- A Workspace attribute `StudioAutoRound = false` turns the auto round off without editing code.

local StudioConfig = {}

-- Every Studio playtest skips the lobby: players are dropped straight into a round, and a new one
-- starts each time the last one ends.
StudioConfig.AutoRound = true
-- One player gets "Solo" (training round) or "Bot" (practice duel); two or more always get a free-for-all.
StudioConfig.AutoRoundKind = "Solo"
StudioConfig.CheckSeconds = 1

-- Idle turns never drop a player, so a test round survives poking at the UI.
StudioConfig.NeverDropIdle = true

return StudioConfig
