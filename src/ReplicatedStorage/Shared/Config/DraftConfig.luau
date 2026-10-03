--!strict
local DraftConfig = {
	Choices = 3,
	Ammo = 2,
	Seconds = 15,
	GraceSeconds = 0.5,
	RerollCost = 5,
	MaxRerolls = 2,
	AllCost = 25,
	-- Per-weapon draw weight by rarity; a missing rarity is never offered.
	RarityWeights = {
		Common = 30,
		Uncommon = 25,
		Rare = 20,
		Epic = 13,
		Legendary = 8,
		Mythic = 4,
	} :: { [string]: number },
}

return DraftConfig
