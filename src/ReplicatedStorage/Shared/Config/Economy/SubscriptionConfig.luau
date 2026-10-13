--!strict
-- Tank Club, the monthly Roblox subscription ($4.99, priced on the Creator Dashboard, not here). `Id` is the
-- dashboard's EXP-... id; empty until it is created, which keeps every Club perk off and the prompt a no-op.
local SubscriptionConfig = {
	Id = "EXP-8006737411222667741",
	-- Medals added to every daily reward claimed while subscribed.
	DailyMedals = 60,
	-- Every free level-road reward claimed while subscribed pays this many times over.
	LevelRewardTimes = 2,
	-- Free weapon-draft rerolls a member gets each day (midnight UTC), before rerolls cost Medals again.
	DailyRerolls = 5,
	-- Every RoadEvery-th level of the level road also opens one paid crate for members, cycling RoadCrates
	-- (CrateConfig ids); an account that may not open paid random items gets RoadNoRandomMedals instead.
	RoadEvery = 10,
	RoadCrates = { "Skin", "Explosion", "War" },
	RoadNoRandomMedals = 150,
}

-- Whether the Club can be bought yet; until then nothing advertises it.
function SubscriptionConfig.IsLive(): boolean
	return SubscriptionConfig.Id ~= ""
end

-- The crate a member's claim at `level` opens, or nil when the level has none.
function SubscriptionConfig.RoadCrate(level: number): string?
	if level < 1 or level % SubscriptionConfig.RoadEvery ~= 0 then
		return nil
	end
	local crates = SubscriptionConfig.RoadCrates
	return crates[(level // SubscriptionConfig.RoadEvery - 1) % #crates + 1]
end

return SubscriptionConfig
