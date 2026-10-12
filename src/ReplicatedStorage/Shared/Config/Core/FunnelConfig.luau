--!strict
-- Recurring analytics funnels (the one-time new-player funnel is OnboardingFunnel). Each attempt is its own funnel
-- session: the first step opens one, later steps count only inside an open attempt and only moving forward, and
-- the last step closes it. The analytics dashboard keys history by funnel and step name: never rename a live one.

export type Funnel = {
	steps: { string },
	-- Steps the client may report (panel opens, claims); every other step is logged by the server alone.
	client: { [string]: boolean }?,
	-- The first step does not restart an attempt that is still open (a second quest finished before claiming).
	keepOpen: boolean?,
}

local FunnelConfig = {}

FunnelConfig.Funnels = {
	-- One per queue: carried to the match server in the teleport data. Practice rounds never open one.
	Match = { steps = { "QueueJoined", "MatchFound", "Arrived", "RoundStarted", "FirstShot", "RoundFinished", "PlayAgain" } },
	Crate = {
		steps = { "CratesShown", "CrateOpened", "RewardClaimed" },
		client = { CratesShown = true, RewardClaimed = true },
	},
	Daily = { steps = { "Offered", "Claimed" }, keepOpen = true },
	Upgrade = {
		steps = { "PanelOpened", "WeaponPicked", "Upgraded" },
		client = { PanelOpened = true, WeaponPicked = true },
	},
	Quest = {
		steps = { "QuestCompleted", "PanelOpened", "RewardClaimed" },
		client = { PanelOpened = true },
		keepOpen = true,
	},
} :: { [string]: Funnel }

-- The least time between two reports of the same step from one client.
FunnelConfig.ClientGapSeconds = 0.5

return FunnelConfig
