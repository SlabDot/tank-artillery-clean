--!strict

-- PLAY AGAIN on a result screen: everyone still on it chooses PLAY AGAIN or LOBBY, the players staying vote on the
-- ground, and the rematch starts in place with bots in the empty seats (RematchService).
local RematchConfig = {}

-- Each player's own time to choose, counted from when their buttons showed (the winner's victory scene runs about
-- 10 s longer than a defeat), so nobody loses the choice before they could make it.
RematchConfig.ChoiceSeconds = 15
-- A client that never reports its buttons is treated as having shown them this long after the round ended.
RematchConfig.SeenFallbackSeconds = 25
-- Then the players staying vote on the ground for this long (less once all have voted).
RematchConfig.VoteSeconds = 10
-- The doors shut over the switch before the rematch starts or the leavers go (TransitionConfig.Seconds plus a margin).
RematchConfig.GoSeconds = 1.2
-- A real match rematches in place only with this many of its players staying; a lone one goes back through the
-- queue to meet new players. Practice and games with bots from the start always rematch.
RematchConfig.MinPlayers = 2
-- Which kinds of match vote on the ground: real matches do; custom games keep the host's choice; practice restarts.
RematchConfig.Vote = { Real = true, Custom = false, Practice = false }

return RematchConfig
