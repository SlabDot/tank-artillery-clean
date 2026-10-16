--!strict

local MatchmakingConfig = {}

-- Seconds the longest-waiting player in a queue waits for real opponents before bots fill the empty seats.
MatchmakingConfig.BotFillSeconds = 30
-- A player with fewer than NewPlayerMatches matches played (the tutorial included) queues in this lobby and gets bots
-- after NewPlayerBotFillSeconds instead: their second and third matches start almost at once, with whoever is queued
-- here, rather than after a long search right after the tutorial.
MatchmakingConfig.NewPlayerMatches = 3
MatchmakingConfig.NewPlayerBotFillSeconds = 5
-- The searching bar fills the empty seats one by one over the last this-many seconds before bots join, so the wait
-- looks like players arriving.
MatchmakingConfig.FakeFillSeconds = 18
-- A game made in PLAY HERE starts by itself AutoStartSeconds after it opens (with bots in the empty seats when they
-- are on), or FullStartSeconds after its last seat fills; the host can still press START sooner.
MatchmakingConfig.Rooms = {
	AutoStartSeconds = 60,
	FullStartSeconds = 5,
	-- While fewer than WhenFewerThan player-made games are open, PLAY HERE also lists games hosted by bots: one per
	-- entry of Sizes, with that many bots (a range) already seated, in one of Modes. Each counts down LifeSeconds (a
	-- range); left alone it closes as if it had started, and a new one opens RespawnSeconds (a range) later. Its bot
	-- stays the host: a player who joins is a guest, and it starts JoinStartSeconds later with its bots, and bots in any
	-- seat still empty. They are listed below the games players made.
	BotRooms = {
		WhenFewerThan = 2,
		Sizes = { { 1, 1 }, { 2, 3 } },
		Modes = { "FFA", "Teams" },
		LifeSeconds = { 35, 75 },
		RespawnSeconds = { 4, 12 },
		JoinStartSeconds = 10,
	},
}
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
	-- Retries for reserving a match server and for a teleport that failed.
	Retries = 3,
	RetrySeconds = 2,
	-- A match server that never received its roster gives up and sends its players back to a lobby.
	RosterWaitSeconds = 20,
	-- Bots in the waiting room appear to join one by one within this long.
	BotJoinSeconds = NumberRange.new(1, 6),
}

return MatchmakingConfig
