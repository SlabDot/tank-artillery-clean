--!strict

local MatchmakingConfig = {}

-- Seconds the longest-waiting player in a queue waits for real opponents before bots fill the empty seats.
MatchmakingConfig.BotFillSeconds = 30
-- A live lobby has two queues: "Local" matches only the players in this server and plays the match right here (up to
-- MaxLocalMatches side by side), "Global" matches across every lobby and teleports to a match server. A queue request
-- that names neither (the queue zones, Play Again from a match server) uses this one.
MatchmakingConfig.DefaultScope = "Global"
-- Matches one server runs side by side, each in its own arena (clients only ever draw their own, so the cost is the
-- server's simulation). A full lobby sends the next local match to a match server of its own instead.
MatchmakingConfig.MaxLocalMatches = 30

-- The cross-server queue (live lobbies) and the match servers it sends players to.
MatchmakingConfig.Global = {
	-- A queued party's ticket lapses this long after its lobby last refreshed it (a lobby that crashed or closed).
	TicketSeconds = 60,
	TicketRefreshSeconds = 15,
	-- How often a lobby with queued parties tries to match each of their modes.
	MatchSeconds = 2,
	-- One lobby matches a mode at a time; its claim lapses after this long.
	LockSeconds = 8,
	-- How often a lobby checks whether its queued parties were matched.
	AssignmentPollSeconds = 1.5,
	AssignmentSeconds = 120,
	RosterSeconds = 900,
	-- How often a lobby reads the queue sizes it shows.
	SizeSeconds = 10,
	-- A match server waits this long for its players to arrive; anyone missing is replaced by a bot.
	ArriveSeconds = 25,
	-- Once everyone has arrived, the round starts after this short beat.
	ReadySeconds = 2,
	-- After the first PLAY AGAIN on a match server, the others have this long to choose before the rematch starts
	-- without them (they go to a lobby, bots take their seats).
	RematchWaitSeconds = 15,
	-- Then the players staying vote on the ground for this long (less once all have voted).
	RematchVoteSeconds = 10,
	-- A real match rematches on its server only with at least this many of its players; fewer go back through the
	-- queue to meet new ones. Practice always rematches.
	RematchMinPlayers = 2,
	-- A VIP's terrain vote counts this many times.
	VipVoteWeight = 2,
	-- Retries for reserving a match server and for a teleport that failed.
	Retries = 3,
	RetrySeconds = 2,
	-- A match server that never received its roster gives up and sends its players back to a lobby.
	RosterWaitSeconds = 20,
	-- Bots in the waiting room appear to join one by one within this long.
	BotJoinSeconds = NumberRange.new(1, 6),
}

return MatchmakingConfig
