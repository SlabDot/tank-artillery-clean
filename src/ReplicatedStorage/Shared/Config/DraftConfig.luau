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
	-- Medals to swap a hand none of whose cards has been fired yet.
	RerollCost = 3,
	-- All Weapons (one shot of every unlocked limited weapon for this hand) is offered once the tank
	-- has finished this many turns. The first AllFreeUses per round are free, then AllCost Medals.
	AllAfterTurns = 6,
	AllFreeUses = 1,
	AllCost = 10,
}

return DraftConfig
