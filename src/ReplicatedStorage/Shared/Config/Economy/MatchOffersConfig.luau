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
}

return MatchOffersConfig
