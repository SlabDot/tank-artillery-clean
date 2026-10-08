--!strict
-- Read only when RunService:IsStudio(); live servers ignore all of this.
-- A Workspace attribute `StudioAutoRound = false` turns the auto round off without editing code.

local StudioConfig = {}

-- Every Studio playtest skips the lobby: players are dropped straight into a round, and a new one
-- starts each time the last one ends.
StudioConfig.AutoRound = false
-- One player gets "Solo" (training round) or "Bot" (practice duel); two or more always get a free-for-all.
StudioConfig.AutoRoundKind = "Solo"
StudioConfig.CheckSeconds = 1

-- No queue wait (fill, solo fallback, lobby cooldown) runs longer than this in Studio.
StudioConfig.QueueSeconds = 5
-- Each player is put in the queue once when they join, so a playtest reaches a match without the queue zone.
StudioConfig.QueueOnJoin = false
-- A lone player whose queue wait runs out gets a practice duel, so there is always an enemy to beat.
StudioConfig.SoloQueueKind = "Bot"

-- Idle turns never drop a player, so a test round survives poking at the UI.
StudioConfig.NeverDropIdle = true

return StudioConfig
