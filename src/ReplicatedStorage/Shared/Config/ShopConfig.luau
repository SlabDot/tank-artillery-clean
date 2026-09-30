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
			{ id = "Heavy", name = "Heavy", kind = "Class", slot = "Heavy", price = 1200 },
			{ id = "Scout", name = "Scout", kind = "Class", slot = "Scout", price = 2000 },
			{ id = "Sapper", name = "Sapper", kind = "Class", slot = "Sapper", price = 2800 },
			{
				id = "Marksman",
				name = "Marksman",
				kind = "Class",
				slot = "Marksman",
				price = 3600,
				requirement = { stat = "Wins", atLeast = 10, text = "Win 10 matches" },
			},
		},
	},
	{
		id = "Cosmetics",
		name = "Cosmetics",
		order = 2,
		entries = {
			{ id = "PaintDesert", name = "Desert Paint", kind = "Cosmetic", slot = "Paint", price = 800 },
			{ id = "PaintNavy", name = "Navy Paint", kind = "Cosmetic", slot = "Paint", price = 1200 },
			{ id = "PaintChecker", name = "Checker Paint", kind = "Cosmetic", slot = "Paint", price = 1600 },
			{
				id = "PaintGold",
				name = "Gold Paint",
				kind = "Cosmetic",
				slot = "Paint",
				price = 9000,
				requirement = { rank = 6, text = "Reach Rank 6" },
			},
			{ id = "DecalStripes", name = "Stripes", kind = "Cosmetic", slot = "Decal", price = 500 },
			{ id = "DecalStar", name = "Star", kind = "Cosmetic", slot = "Decal", price = 900 },
			{
				id = "DecalCrown",
				name = "Champion Crown",
				kind = "Cosmetic",
				slot = "Decal",
				price = 7500,
				requirement = { stat = "Wins", atLeast = 100, text = "Win 100 matches" },
			},
		},
	},
	{
		id = "Effects",
		name = "Effects",
		order = 3,
		entries = {
			{ id = "TrailDust", name = "Dust Trail", kind = "Effect", slot = "Trail", price = 1000 },
			{ id = "TrailSparks", name = "Spark Trail", kind = "Effect", slot = "Trail", price = 1800 },
			{ id = "BlastSmoke", name = "Smoke Blast", kind = "Effect", slot = "BlastEffect", price = 1500 },
			{
				id = "BlastConfetti",
				name = "Confetti Blast",
				kind = "Effect",
				slot = "BlastEffect",
				price = 3500,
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
