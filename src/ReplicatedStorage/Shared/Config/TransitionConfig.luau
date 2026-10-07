--!strict
-- The MatchTransition doors: they close over the screen while the scene behind them changes (lobby to arena,
-- won round to victory scene, arena back to lobby) and open once it has loaded.

local TransitionConfig = {
	-- Seconds for the doors to slide shut, and again to slide open.
	Seconds = 0.7,
	-- The doors stay shut at least this long, so the logo registers even when the next scene is ready at once.
	MinShutSeconds = 0.6,
	-- The doors open once the new ground has drawn, or after this long at worst.
	MaxLoadSeconds = 2.5,
	-- Seconds before the Ending phase runs out that the doors start closing, so they are shut as the lobby loads.
	LobbyLead = 0.15,
}

return TransitionConfig
