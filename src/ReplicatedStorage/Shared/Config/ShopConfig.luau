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
		id = "Classes",
		name = "Classes",
		order = 1,
		entries = {
			{ id = "Runner", name = "Runner", kind = "Class", slot = "Runner", price = 1200 },
			{ id = "Ghost", name = "Ghost", kind = "Class", slot = "Ghost", price = 2000 },
			{ id = "Tinkerer", name = "Tinkerer", kind = "Class", slot = "Tinkerer", price = 2800 },
			{
				id = "Medic",
				name = "Medic",
				kind = "Class",
				slot = "Medic",
				price = 3600,
				requirement = { stat = "Escapes", atLeast = 10, text = "Escape 10 times" },
			},
			{
				id = "Scout",
				name = "Scout",
				kind = "Class",
				slot = "Scout",
				price = 6000,
				requirement = { stat = "SecretsFound", atLeast = 15, text = "Find 15 secrets" },
			},
		},
	},
	{
		id = "Cosmetics",
		name = "Cosmetics",
		order = 2,
		entries = {
			{ id = "SkinIntruder", name = "Intruder", kind = "Cosmetic", slot = "Skin", price = 800 },
			{ id = "SkinNightCrew", name = "Night Crew", kind = "Cosmetic", slot = "Skin", price = 1200 },
			{ id = "SkinMeterReader", name = "Meter Reader", kind = "Cosmetic", slot = "Skin", price = 1600 },
			{
				id = "SkinNeighbour",
				name = "The Neighbour",
				kind = "Cosmetic",
				slot = "Skin",
				price = 9000,
				requirement = { rank = 6, text = "Reach Rank 6" },
			},
			{ id = "HatBeanie", name = "Beanie", kind = "Cosmetic", slot = "Hat", price = 500 },
			{ id = "HatHardHat", name = "Hard Hat", kind = "Cosmetic", slot = "Hat", price = 900 },
			{
				id = "HatCrown",
				name = "Escape Artist Crown",
				kind = "Cosmetic",
				slot = "Hat",
				price = 7500,
				requirement = { stat = "Escapes", atLeast = 100, text = "Escape 100 times" },
			},
		},
	},
	{
		id = "Effects",
		name = "Effects",
		order = 3,
		entries = {
			{ id = "TrailDust", name = "Dust Trail", kind = "Effect", slot = "Trail", price = 1000 },
			{ id = "TrailStatic", name = "Static Trail", kind = "Effect", slot = "Trail", price = 1800 },
			{ id = "DeathSmoke", name = "Smoke Out", kind = "Effect", slot = "DeathEffect", price = 1500 },
			{
				id = "DeathVhs",
				name = "Signal Lost",
				kind = "Effect",
				slot = "DeathEffect",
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
