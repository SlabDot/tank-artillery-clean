--!strict
-- Robux offers around a match (docs/MONETIZATION.md). Each is a button the player chooses, never a popup.

local MatchOffersConfig = {}

-- Double the Medals a match just paid: shown on the results screen, bought at most once per match.
MatchOffersConfig.DoubleMedals = {
	Product = "DoubleMedals",
	Robux = 5,
	-- A match that paid fewer Medals than this shows no offer.
	MinMedals = 5,
	-- How long after the match pays out the offer can still be opened.
	WindowSeconds = 120,
}

-- Take control of a bot teammate's tank after being destroyed: once per match, only with a bot on your team.
MatchOffersConfig.BotTakeover = {
	Product = "BotTakeover",
	Robux = 9,
	-- The same takeover bought with Medals instead: a steep price, so it is a real choice to spend them on it.
	Medals = 39,
}

-- Call in an airdrop crate while spectating after being destroyed: it lands at a random spot at the start of the next
-- round. As often as you like, one at a time: the next can be bought once the last one has landed.
MatchOffersConfig.SpectatorAirdrop = {
	Product = "SpectatorAirdrop",
	Robux = 5,
	Medals = 25,
}

-- Respawn after your tank is destroyed in a Campaign or Daily Challenge stage: the stage pauses on a CONTINUE?
-- countdown, and buying brings your tank back at full health. As often as you like, each one paid.
MatchOffersConfig.StageRespawn = {
	Product = "StageRespawn",
	Robux = 15,
	-- How long the CONTINUE? countdown waits before the stage counts as lost.
	ContinueSeconds = 10,
	-- Extra time once the purchase prompt opens, so paying never races the countdown.
	PromptGraceSeconds = 30,
}

return MatchOffersConfig
