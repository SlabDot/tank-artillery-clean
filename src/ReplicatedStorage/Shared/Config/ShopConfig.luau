--!strict

export type EntryKind = "Class" | "Cosmetic" | "Effect"

export type Requirement = {
	stat: string?,
	atLeast: number?,
	rank: number?,
	gamepass: string?,
	text: string,
}

export type Entry = {
	id: string,
	name: string,
	kind: EntryKind,
	-- Cosmetic slot, or the class id for a Class entry.
	slot: string?,
	price: number,
	icon: string?,
	preview: string?,
	-- Present when the entry is gated on something beyond price. Both gates must pass.
	requirement: Requirement?,
}

export type Category = {
	id: string,
	name: string,
	order: number,
	entries: { Entry },
}

local ShopConfig = {}

-- Nothing in this shop rotates or restocks: it is a static catalogue with persistent ownership.
-- An owned entry shows Owned, a gated entry shows requirement.text verbatim.
ShopConfig.Categories = {
	{
		id = "Tanks",
		name = "Tanks",
		order = 1,
		entries = {
			{ id = "Heavy", name = "Heavy", kind = "Class", slot = "Heavy", price = 12 },
			{ id = "Scout", name = "Scout", kind = "Class", slot = "Scout", price = 20 },
			{ id = "Sapper", name = "Sapper", kind = "Class", slot = "Sapper", price = 28 },
			{
				id = "Marksman",
				name = "Marksman",
				kind = "Class",
				slot = "Marksman",
				price = 36,
				requirement = { stat = "Wins", atLeast = 10, text = "Win 10 matches" },
			},
		},
	},
	{
		id = "Cosmetics",
		name = "Cosmetics",
		order = 2,
		entries = {
			{ id = "PaintDesert", name = "Desert Paint", kind = "Cosmetic", slot = "Paint", price = 8 },
			{ id = "PaintNavy", name = "Navy Paint", kind = "Cosmetic", slot = "Paint", price = 12 },
			{ id = "PaintChecker", name = "Checker Paint", kind = "Cosmetic", slot = "Paint", price = 16 },
			{
				id = "PaintGold",
				name = "Gold Paint",
				kind = "Cosmetic",
				slot = "Paint",
				price = 90,
				requirement = { rank = 6, text = "Reach Rank 6" },
			},
			{ id = "DecalStripes", name = "Stripes", kind = "Cosmetic", slot = "Decal", price = 5 },
			{ id = "DecalStar", name = "Star", kind = "Cosmetic", slot = "Decal", price = 9 },
			{
				id = "DecalCrown",
				name = "Champion Crown",
				kind = "Cosmetic",
				slot = "Decal",
				price = 75,
				requirement = { stat = "Wins", atLeast = 100, text = "Win 100 matches" },
			},
		},
	},
	{
		id = "Effects",
		name = "Effects",
		order = 3,
		entries = {
			{ id = "TrailDust", name = "Dust Trail", kind = "Effect", slot = "Trail", price = 10 },
			{ id = "TrailSparks", name = "Spark Trail", kind = "Effect", slot = "Trail", price = 18 },
			{ id = "BlastSmoke", name = "Smoke Blast", kind = "Effect", slot = "BlastEffect", price = 15 },
			{
				id = "BlastConfetti",
				name = "Confetti Blast",
				kind = "Effect",
				slot = "BlastEffect",
				price = 35,
				requirement = { stat = "MatchesPlayed", atLeast = 50, text = "Play 50 matches" },
			},
			{
				id = "TrailGold",
				name = "Gold Trail",
				kind = "Effect",
				slot = "Trail",
				price = 0,
				requirement = { gamepass = "VIP", text = "Requires the VIP gamepass" },
			},
		},
	},
} :: { Category }

return ShopConfig
