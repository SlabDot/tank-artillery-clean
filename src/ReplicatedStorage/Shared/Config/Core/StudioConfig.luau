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

-- No queue wait (bot fill, lobby cooldown) runs longer than this in Studio.
StudioConfig.QueueSeconds = 5
-- Each player is put in the queue once when they join, so a playtest reaches a match without the queue zone.
StudioConfig.QueueOnJoin = false

-- Acts out a match server: the waiting-for-players screen, then the round with you and bots in every other seat
-- (there are no teleports in Studio, so a live match server is the only other way to see it).
-- Also on with the Workspace attribute `StudioFakeMatchServer = true` (and `StudioFakeMatchMode` picks the mode), so
-- it can be switched in Studio's Properties without editing code.
StudioConfig.FakeMatchServer = false
StudioConfig.FakeMatchMode = "Duel"
-- Pretend players (real accounts that will never come) seated in the fake match: the waiting room shows them on their
-- way, and when FakeArriveSeconds runs out a bot takes each of their seats, as on a live server.
StudioConfig.FakeNoShowIds = { 156, 261 }
StudioConfig.FakeArriveSeconds = 8

-- Idle turns never drop a player, so a test round survives poking at the UI.
StudioConfig.NeverDropIdle = true

return StudioConfig
