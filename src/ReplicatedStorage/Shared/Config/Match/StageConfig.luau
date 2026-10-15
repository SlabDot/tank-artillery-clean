--!strict
-- Bot stages: the Campaign's chapters and the Daily Challenge pool. A stage is a practice match (it pays like the
-- practice duel) with its own map, bots and twist, scored in stars: always for winning, then for finishing above
-- `health` of your tank's health and within `turns` of your own turns. Campaign pays `firstClear` once per stage.

export type Skill = "Easy" | "Normal" | "Hard" | "Boss"
-- A bot's look, skin and explosion are rolled like a queue bot's; `skinId`, `explosionId` and `weapons` (added to
-- what its level unlocks) pin them instead, for a boss's signature tank and arsenal.
export type BotSpec = {
	name: string,
	level: number,
	skill: Skill,
	health: number?,
	skinId: string?,
	explosionId: string?,
	weapons: { string }?,
}
-- The daily board picks one of each every day.
export type DailyKind = "Duel" | "Twist" | "Outnumbered"
export type Stage = {
	id: string,
	name: string,
	blurb: string,
	-- A SceneryConfig theme name.
	map: string,
	-- "Duel" for one bot; "Teams" seats every bot on the other side and every ally on yours (four tanks at most).
	mode: "Duel" | "Teams",
	bots: { BotSpec },
	allies: { BotSpec }?,
	-- Multipliers on the usual wind and on your fuel, and the share of your health you start on.
	wind: number?,
	fuel: number?,
	startHealth: number?,
	-- How much more often armor refreshes (TankConfig.ArmorRefreshRounds / this), and a multiplier on the Repair
	-- Orb's spawn weight.
	armorRegen: number?,
	repairOrbs: number?,
	kind: DailyKind?,
	stars: { health: number, turns: number },
	firstClear: number?,
	boss: boolean?,
}
export type Chapter = { id: string, name: string, stages: { Stage }, chestMedals: number, starsToUnlock: number }

local StageConfig = {}

-- The Campaign shows COMING SOON (and its stages can't be played) until this is true; Daily Challenges always run.
StageConfig.CampaignOpen = false

-- How a bot of each skill plays (BotService's tuning). `Miss` scales how far its planned misses land (BotConfig.Miss
-- is a queue bot's) and `ZeroInFloor` how close its walked-in shots get at best (see BotConfig.ZeroIn).
StageConfig.Skills = {
	Easy = { ThinkSeconds = 2.2, AngleJitter = 7, PowerJitter = 9, SpecialChance = 0.2, Miss = 2.6, ZeroInFloor = 0.62 },
	Normal = { ThinkSeconds = 1.8, AngleJitter = 4, PowerJitter = 5, SpecialChance = 0.4, Miss = 2, ZeroInFloor = 0.7 },
	Hard = { ThinkSeconds = 1.4, AngleJitter = 2, PowerJitter = 3, SpecialChance = 0.55, Miss = 1.6, ZeroInFloor = 0.75 },
	Boss = { ThinkSeconds = 1.6, AngleJitter = 2.5, PowerJitter = 3.5, SpecialChance = 0.6, Miss = 1.6, ZeroInFloor = 0.71 },
}
-- In a stage, the player's tank has this much more max health, and every bot's hitbox is this many studs wider all
-- round, so a near miss on it still counts as a hit.
StageConfig.PlayerHealthMul = 1.5
StageConfig.BotHitboxPad = 3

StageConfig.Chapters = {
	{
		id = "Meadow",
		name = "Sunny Meadow",
		chestMedals = 200,
		starsToUnlock = 0,
		stages = {
			{
				id = "1-1",
				name = "Training Ground",
				blurb = "Learn the ropes against a rookie",
				map = "Sunny Meadow",
				mode = "Duel",
				bots = { { name = "Rookie Rex", level = 3, skill = "Easy" } },
				stars = { health = 0.5, turns = 8 },
				firstClear = 25,
			},
			{
				id = "1-2",
				name = "Windy Hill",
				blurb = "The wind blows twice as hard",
				map = "Sunny Meadow",
				mode = "Duel",
				bots = { { name = "Gusty Gus", level = 5, skill = "Normal" } },
				wind = 2,
				stars = { health = 0.5, turns = 8 },
				firstClear = 30,
			},
			{
				id = "1-3",
				name = "Two's Company",
				blurb = "Two bots team up on you",
				map = "Sunny Meadow",
				mode = "Teams",
				bots = { { name = "Pip", level = 4, skill = "Easy" }, { name = "Squeak", level = 4, skill = "Easy" } },
				stars = { health = 0.4, turns = 10 },
				firstClear = 40,
			},
			{
				id = "1-4",
				name = "Running Low",
				blurb = "Almost no fuel: aim, don't drive",
				map = "Sunny Meadow",
				mode = "Duel",
				bots = { { name = "Sarge Bolt", level = 8, skill = "Normal" } },
				fuel = 0.35,
				stars = { health = 0.5, turns = 9 },
				firstClear = 50,
			},
			{
				id = "1-5",
				name = "Big Bertha",
				blurb = "BOSS: a tank with triple health",
				map = "Sunny Meadow",
				mode = "Duel",
				bots = {
					{
						name = "Big Bertha",
						level = 12,
						skill = "Boss",
						health = 300,
						skinId = "Arcade",
						explosionId = "GalaxyGulp",
						weapons = { "BunkerBuster", "SteelStampede" },
					},
				},
				stars = { health = 0.3, turns = 14 },
				firstClear = 100,
				boss = true,
			},
		},
	},
} :: { Chapter }

-- Three of these are picked for each day (UTC); clearing all three pays that day's DailyPrizes entry.
StageConfig.DailyCount = 3
StageConfig.DailyMedals = 20
-- A boss daily (`boss`) is the hardest of the day and pays this instead.
StageConfig.DailyBossMedals = 40
-- SKIP on a daily card: a Robux product (DevProducts.DailySkip) that counts that challenge as cleared, Medals and all.
StageConfig.DailySkipProduct = "DailySkip"
-- A daily is fought on one of these rough ArenaConfig.MapStyles, picked at random; gentle ground made them too easy.
StageConfig.DailyMapStyles = { "Mountains", "Spiky" }
-- Clearing all three pays one prize that changes every day, cycling this list: Medals, or an item (CrateConfig.Items)
-- opened at once. An account that may not get random items (a SKIP is bought with Robux) gets NoRandomMedals instead.
export type Prize = { kind: "Medals" | "Item", amount: number?, id: string? }
StageConfig.DailyPrizes = {
	{ kind = "Item", id = "WheelSpin" },
	{ kind = "Medals", amount = 30 },
	{ kind = "Item", id = "PickCard" },
	{ kind = "Item", id = "UniversalCrate" },
	{ kind = "Medals", amount = 30 },
	{ kind = "Item", id = "UniversalCrate" },
	{ kind = "Item", id = "RareCrate" },
} :: { Prize }
StageConfig.DailyPrizeNoRandomMedals = 30
StageConfig.DailySkipRobux = 15
StageConfig.Daily = {
	{
		id = "D-Sniper",
		kind = "Duel",
		name = "Sniper Duel",
		blurb = "No wind at all, one sharp shooter",
		map = "Moon Pop",
		mode = "Duel",
		bots = { { name = "Deadeye", level = 10, skill = "Hard", weapons = { "UnicornDart" } } },
		wind = 0,
		stars = { health = 0.5, turns = 8 },
	},
	{
		id = "D-GangUp",
		kind = "Outnumbered",
		name = "Gang Up",
		blurb = "You against three",
		map = "Dino Dig",
		mode = "Teams",
		bots = {
			{ name = "Grit", level = 6, skill = "Normal" },
			{ name = "Grime", level = 6, skill = "Normal" },
			{ name = "Gravel", level = 6, skill = "Hard" },
		},
		stars = { health = 0.3, turns = 12 },
	},
	{
		id = "D-LastStand",
		kind = "Twist",
		name = "Last Stand",
		blurb = "You start on a third of your health",
		map = "Frosty Fizz",
		mode = "Duel",
		bots = { { name = "Frostbite", level = 8, skill = "Normal" } },
		startHealth = 0.35,
		stars = { health = 0.2, turns = 8 },
	},
	{
		id = "D-Hurricane",
		kind = "Twist",
		name = "Hurricane",
		blurb = "Triple wind: read it or miss",
		map = "Tropical Tumble",
		mode = "Duel",
		bots = { { name = "Cyclone", level = 8, skill = "Normal", weapons = { "WarthogRun" } } },
		wind = 3,
		stars = { health = 0.5, turns = 10 },
	},
	{
		id = "D-Empty",
		kind = "Twist",
		name = "Running on Empty",
		blurb = "A quarter tank of fuel",
		map = "Candy Canyon",
		mode = "Duel",
		bots = { { name = "Sugar Rush", level = 9, skill = "Normal" } },
		fuel = 0.25,
		stars = { health = 0.5, turns = 9 },
	},
	{
		id = "D-Boss",
		kind = "Duel",
		name = "Boss Brawl",
		blurb = "A boss tank with extra health",
		map = "Dino Dig",
		mode = "Duel",
		bots = {
			{
				name = "T-Wrecks",
				level = 14,
				skill = "Boss",
				health = 260,
				skinId = "Dragon",
				explosionId = "DragonHiccup",
				weapons = { "Doomsday", "DirtShark" },
			},
		},
		stars = { health = 0.3, turns = 14 },
		boss = true,
	},
	{
		id = "D-Twins",
		kind = "Outnumbered",
		name = "Twin Trouble",
		blurb = "Two sharp bots side by side",
		map = "Moon Pop",
		mode = "Teams",
		bots = { { name = "Tick", level = 9, skill = "Normal" }, { name = "Tock", level = 9, skill = "Normal" } },
		stars = { health = 0.4, turns = 12 },
	},
	{
		id = "D-Frost",
		kind = "Duel",
		name = "Frost Duel",
		blurb = "One cold, careful sharpshooter",
		map = "Frosty Fizz",
		mode = "Duel",
		bots = { { name = "Icicle", level = 12, skill = "Hard" } },
		stars = { health = 0.5, turns = 8 },
	},
	{
		id = "D-Hero",
		kind = "Outnumbered",
		name = "Hero Mode",
		blurb = "Three rookies: your armor grows for each one",
		map = "Tropical Tumble",
		mode = "Teams",
		bots = {
			{ name = "Pebble", level = 5, skill = "Easy" },
			{ name = "Pothole", level = 5, skill = "Easy" },
			{ name = "Puddle", level = 5, skill = "Easy" },
		},
		repairOrbs = 2,
		stars = { health = 0.4, turns = 12 },
	},
	{
		id = "D-ArmorUp",
		kind = "Twist",
		name = "Armor Up",
		blurb = "Armor refreshes every other round: hide and strike",
		map = "Candy Canyon",
		mode = "Duel",
		bots = { { name = "Bulwark", level = 10, skill = "Normal" } },
		armorRegen = 2,
		stars = { health = 0.5, turns = 12 },
	},
	{
		id = "D-RepairRush",
		kind = "Twist",
		name = "Repair Rush",
		blurb = "Repair Orbs everywhere: grab them as you fight",
		map = "Moon Pop",
		mode = "Duel",
		bots = { { name = "Wrench", level = 10, skill = "Normal" } },
		repairOrbs = 4,
		stars = { health = 0.6, turns = 10 },
	},
	{
		id = "D-Bodyguard",
		kind = "Outnumbered",
		name = "Bodyguard",
		blurb = "You and an ally against a boss and its minion",
		map = "Dino Dig",
		mode = "Teams",
		allies = { { name = "Buddy", level = 8, skill = "Normal" } } :: { BotSpec },
		bots = {
			{ name = "Warlord", level = 13, skill = "Boss", health = 220, skinId = "Pirate", weapons = { "BunkerBuster" } },
			{ name = "Grunt", level = 7, skill = "Easy" },
		},
		stars = { health = 0.4, turns = 12 },
		boss = true,
	},
	{
		id = "D-SuddenDeath",
		kind = "Twist",
		name = "Sudden Death",
		blurb = "Everyone starts on a third of their health",
		map = "Frosty Fizz",
		mode = "Duel",
		bots = { { name = "Glass", level = 10, skill = "Normal", health = 50 } },
		startHealth = 0.34,
		stars = { health = 0.5, turns = 5 },
	},
} :: { Stage }

-- The order the day's three picks show in.
StageConfig.DailyKinds = { "Duel", "Twist", "Outnumbered" } :: { DailyKind }

local byId: { [string]: Stage } = {}
for _, chapter in StageConfig.Chapters do
	for _, stage in chapter.stages do
		byId[stage.id] = stage
	end
end
for _, stage in StageConfig.Daily do
	byId[stage.id] = stage
end

function StageConfig.Get(id: string): Stage?
	return byId[id]
end

function StageConfig.IsDaily(id: string): boolean
	return string.sub(id, 1, 2) == "D-"
end

-- The chapter holding campaign stage `id`, and the stage's place in it.
function StageConfig.ChapterOf(id: string): (Chapter?, number?)
	for _, chapter in StageConfig.Chapters do
		for index, stage in chapter.stages do
			if stage.id == id then
				return chapter, index
			end
		end
	end
	return nil, nil
end

-- The UTC day number, which the daily board and its picks are keyed on.
function StageConfig.Day(now: number): number
	return now // 86400
end

-- The daily stage ids for `day`: the same for everyone, one of each DailyKinds from a draw seeded by the day, then
-- any more from the rest of the pool.
function StageConfig.DailyPicks(day: number): { string }
	local random = Random.new(day * 7919 + 17)
	local picks, taken = {}, {}
	for _, kind in StageConfig.DailyKinds do
		local options = {}
		for _, stage in StageConfig.Daily do
			if stage.kind == kind then
				table.insert(options, stage.id)
			end
		end
		if #options > 0 and #picks < StageConfig.DailyCount then
			local id = options[random:NextInteger(1, #options)]
			table.insert(picks, id)
			taken[id] = true
		end
	end
	for _, stage in StageConfig.Daily do
		if #picks >= StageConfig.DailyCount then
			break
		end
		if not taken[stage.id] then
			table.insert(picks, stage.id)
		end
	end
	return picks
end

-- The item clearing all of `day`'s challenges pays.
function StageConfig.DailyPrize(day: number): Prize
	local prizes = StageConfig.DailyPrizes
	return prizes[day % #prizes + 1]
end

function StageConfig.DailyMedalsFor(stage: Stage): number
	return if stage.boss then StageConfig.DailyBossMedals else StageConfig.DailyMedals
end

-- Stars earned: 1 for winning, +1 at or above the stage's health share, +1 within its turn count.
function StageConfig.Stars(stage: Stage, won: boolean, healthShare: number, turns: number): number
	if not won then
		return 0
	end
	return 1 + (if healthShare >= stage.stars.health then 1 else 0) + (if turns <= stage.stars.turns then 1 else 0)
end

return StageConfig
