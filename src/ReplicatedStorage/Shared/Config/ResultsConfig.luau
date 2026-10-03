--!strict
-- The end-of-round screen: what it says for each way a round can end, and what its two
-- buttons offer. A drawn or abandoned round reads the same for everyone; otherwise the
-- player's own status decides between Won and Lost.

export type Result = {
	title: string,
	quote: string,
}

local ResultsConfig = {}

ResultsConfig.Results = {
	Won = {
		title = "VICTORY!",
		quote = "Last tank standing.",
	},
	Lost = {
		title = "DESTROYED",
		quote = "Your tank is scrap. Shape the next shot better.",
	},
	Draw = {
		title = "DRAW",
		quote = "Nobody walked away from that one.",
	},
	Abandoned = {
		title = "MATCH CANCELLED",
		quote = "Everyone left the arena.",
	},
} :: { [string]: Result }

-- The authored Round Won / Round Lost screen shows first, filling the account XP bar, before the result card.
ResultsConfig.Splash = {
	Seconds = 3,
	FillSeconds = 1.2,
}

ResultsConfig.Timer = {
	Text = "Returning in %d seconds...",
	Done = "Returning to the lobby...",
}

-- Buying the team back into a lost round needs a server rule that does not exist yet, so the
-- button stays hidden. Turning it on is this flag plus a service that honours the request.
ResultsConfig.Revive = {
	Enabled = false,
	Cost = 100,
	Label = "Revive Everyone",
}

ResultsConfig.PlayAgain = {
	Label = "Play again with the same players (%d)",
	Queued = "Queued for the next round (%d)",
}

return ResultsConfig
