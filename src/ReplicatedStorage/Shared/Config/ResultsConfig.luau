--!strict
-- The end-of-round screen: what it says for each way a round can end, and what its two
-- buttons offer. The key is picked from the player's own status first, so an escapee never
-- reads "you lost" because the team was wiped behind them.

export type Result = {
	title: string,
	quote: string,
}

local ResultsConfig = {}

ResultsConfig.Results = {
	Escaped = {
		title = "YOU ESCAPED!",
		quote = "You made it out. Joe is still in there, waiting.",
	},
	TeamEscaped = {
		title = "THEY GOT OUT",
		quote = "Your team escaped without you.",
	},
	Caught = {
		title = "YOU LOST :(",
		quote = "Everyone died.. Joe continues his plans.",
	},
	TimeUp = {
		title = "OUT OF TIME",
		quote = "Joe outlasted you. The house keeps its secrets.",
	},
} :: { [string]: Result }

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
	Label = "Play again with the same team (%d)",
	Queued = "Queued for the next round (%d)",
}

return ResultsConfig
