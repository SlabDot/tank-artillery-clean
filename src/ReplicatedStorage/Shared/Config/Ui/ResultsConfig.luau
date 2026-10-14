--!strict
-- The end-of-round screen: what its banner says for each way a round can end, and what its
-- button offers. A drawn or abandoned round reads the same for everyone; otherwise the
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

-- A won round turns the arena into a victory scene (ReplicatedStorage.Assets.VictoryStage): your side's tanks
-- on the left, the enemies on the right, fireworks behind. The transition doors (TransitionConfig) close
-- CloseDelay after the win and open once the rebuilt ground has loaded.
ResultsConfig.Stage = {
	Seconds = 6,
	CloseDelay = 0.6,
	-- The doors open on a close shot of the winner, which pulls back to the whole line-up over PushSeconds; the
	-- name cards pop in once CardsAt of the pull-back has played.
	PushSeconds = 2,
	CardsAt = 0.7,
	RocketSeconds = 0.6,
	FireworkGap = 0.4,
	-- Each later firework waits FireworkGap, give or take this share of it.
	FireworkJitter = 0.4,
	OpeningVolley = 3,
	VolleyStagger = 0.15,
	LevelText = "LEVEL %d",
}

-- Buying the team back into a lost round needs a server rule that does not exist yet, so the
-- button stays hidden. Turning it on is this flag plus a service that honours the request.
ResultsConfig.Revive = {
	Enabled = false,
	Cost = 100,
	Label = "Revive Everyone",
}

-- The result screen's choice (RematchService): PLAY AGAIN with how many are in, the bar's countdown, and what
-- happens next. In a party only the leader chooses PLAY AGAIN, for everyone.
ResultsConfig.PlayAgain = {
	-- The choice card's title; the first match offers only LOBBY, so it says this instead.
	Title = "PLAY AGAIN?",
	DoneTitle = "WELL PLAYED!",
	Label = "PLAY AGAIN",
	-- Players in for it, out of everyone still choosing.
	Count = "PLAY AGAIN %d/%d",
	-- A lost stage (Daily Challenge or campaign) replays it.
	Retry = "RETRY",
	Again = "READY!",
	AgainCount = "READY! %d/%d",
	Leader = "LEADER DECIDES",
	-- The bar over the buttons: before everyone's buttons have shown, then the seconds left to choose.
	Waiting = "WAITING FOR PLAYERS...",
	Choose = "CHOOSE  ·  %d",
	Chosen = "WAITING FOR PLAYERS  ·  %d",
	-- A real match needs this many staying to rematch here.
	Need = "NEEDS %d TO PLAY AGAIN",
	Bot = "+1 BOT",
	Bots = "+%d BOTS",
	-- Each player's row on the choice; DECIDING gets animated dots.
	Status = { In = "READY!", Out = "LEAVING", Deciding = "DECIDING" },
	-- What happens next, shown as the doors close.
	Starting = "GET READY!",
	Home = "BACK TO THE LOBBY",
	Alone = "NOBODY ELSE STAYED",
	Finding = "FINDING NEW PLAYERS...",
}

return ResultsConfig
