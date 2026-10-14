--!strict

-- How the lobby paces what opens by itself, and which HUD buttons a new player sees. Matches are counted with the
-- tutorial match, so a player first in the lobby after it has played 1.
local LobbyPaceConfig = {}

-- Nothing opens by itself this long after arriving in the lobby (joining, or back from a match), so the lobby is seen
-- first, nor this long after the last popup or panel closed, so one never chains straight into the next.
LobbyPaceConfig.ArriveQuietSeconds = 3
LobbyPaceConfig.GapSeconds = 2.5
-- A wish to open is forgotten this long after its controller last asked, so a stale one never blocks the queue.
LobbyPaceConfig.WishSeconds = 1.5

export type Moment = {
	-- Lower opens first when several wait at once.
	priority: number,
	-- An offer opens only once the player has played OfferAfterMatches, and at most MaxOffersPerVisit per visit.
	offer: boolean,
}

-- Each thing that may open by itself. Rewards for what the player just did always get their turn; offers are capped.
LobbyPaceConfig.Moments = {
	CampaignResult = { priority = 1, offer = false },
	LevelUp = { priority = 2, offer = false },
	Reveal = { priority = 3, offer = false },
	Unlock = { priority = 4, offer = false },
	StreakSave = { priority = 5, offer = true },
	Event = { priority = 6, offer = true },
} :: { [string]: Moment }

LobbyPaceConfig.OfferAfterMatches = 5
LobbyPaceConfig.MaxOffersPerVisit = 1

-- Matches played before each lobby feature shows. A feature at 1 or less is there from the first lobby visit. The
-- lobby guide's steps wait for their feature (GuideSteps), so the guide spreads over the first few visits. SHOP and
-- TANKS always show: they share the bottom row with PLAY's gap, and hiding either would slide the other under PLAY.
LobbyPaceConfig.Unlocks = {
	Supply = 2,
	Weapons = 2,
	Quests = 3,
	Crates = 3,
	Gifts = 3,
	Offers = 1,
	Party = 1,
	Profile = 1,
	Leaderboards = 4,
	Event = 5,
} :: { [string]: number }

-- The lobby HUD parts (paths under LobbyHud/HUD_3) each feature shows. Crates, Event and Offers are shown by their
-- own controllers, which also check the unlock.
LobbyPaceConfig.HudParts = {
	Supply = { "Container_Right/supply_drop" },
	Weapons = { "Container_Left/buttons_1_frame/weapons_button" },
	Quests = { "Container_Left/buttons_2_frame/tasks_button" },
	Gifts = { "Container_Left/buttons_2_frame/rewards_button" },
	Party = { "Container_Right/party_background" },
	Profile = { "Container_Left/buttons_2_frame/career_button" },
	Leaderboards = { "Container_Left/buttons_2_frame/leaderboards_button" },
} :: { [string]: { string } }

-- The NEW! toast when features unlock, and what each is called on it.
LobbyPaceConfig.UnlockNames = {
	Supply = "SUPPLY DROPS",
	Weapons = "WEAPONS",
	Quests = "QUESTS",
	Crates = "CRATES",
	Gifts = "GIFTS",
	Party = "PARTIES",
	Profile = "PROFILE",
	Leaderboards = "LEADERBOARDS",
	Event = "EVENTS",
} :: { [string]: string }
LobbyPaceConfig.UnlockPop = 1.35

-- The lobby guide step (FirstMatchConfig.LobbyFlow) each feature-bound step waits for. A step waiting on a feature
-- pauses the guide, and the player plays on their own until it unlocks.
LobbyPaceConfig.GuideSteps = {
	WeaponCrate = "Supply",
	Weapons = "Weapons",
	Complete = "Quests",
	BuyCrate = "Crates",
	Invite = "Party",
} :: { [string]: string }

return LobbyPaceConfig
