--!strict
local DraftConfig = {
	-- Weapons in a hand, drawn with equal chance from the tank's unlocked limited weapons, no repeats.
	-- Each card comes with its weapon's ammo; the unlimited default weapon is always available besides.
	Choices = 3,
	-- Shots of each weapon that All Weapons gives.
	UsesPerCard = 1,
	-- A new hand replaces the old one at round start and then every this many of the tank's turns.
	TurnsPerHand = 3,
	-- How long the hand stays on screen. The hand is usable at once; reroll and All Weapons need it open.
	Seconds = 8,
	GraceSeconds = 0.5,
	-- Medals to swap a hand none of whose cards has been fired yet: RerollCost for the round's first reroll, then
	-- RerollCostStep more for each one after (1, 2, 3...).
	RerollCost = 1,
	RerollCostStep = 1,
	-- All Weapons (one shot of every unlocked limited weapon for this hand) is offered once the tank
	-- has finished this many turns. It is sold for Robux only (DevProducts DraftAllWeapons); a reroll can also be
	-- bought for Robux (DraftReroll) when the player is short of Medals.
	AllAfterTurns = 6,
	-- The Robux prices of those two dev products (set on the products themselves; kept here for the refund a
	-- purchase that can no longer apply pays back in Medals).
	RerollRobux = 5,
	AllRobux = 15,
}

return DraftConfig
