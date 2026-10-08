--!strict
-- The MatchTransition doors: they close over the screen while the scene behind them changes (lobby to arena,
-- won round to victory scene, arena back to lobby) and open once it has loaded.

local TransitionConfig = {
	-- Seconds for the doors to slide shut, and again to slide open.
	Seconds = 0.85,
	-- The doors stay shut at least this long, so the logo registers even when the next scene is ready at once.
	MinShutSeconds = 1.2,
	-- The doors open once the new ground has drawn and the map's backdrop art has loaded, or after this at worst.
	MaxLoadSeconds = 4,
	-- Seconds before the Ending phase runs out that the doors start closing, so they are shut as the lobby loads.
	LobbyLead = 0.15,
}

return TransitionConfig
