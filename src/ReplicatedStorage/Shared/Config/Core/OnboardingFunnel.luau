--!strict
-- The new-player funnel, in the order a new player meets it: the first match against the Rookie Bot (its starter
-- rolls and aim hint), then the lobby guide (claim the level-up crate on the level road, equip its skin, the victory
-- crate's weapon and its upgrade), a rematch against the bot that has them pick that weapon, the training chest
-- spent on a crate, a real queue, and after that first real match a nudge to invite a friend. FirstMatchService
-- logs every step.
-- AnalyticsService:LogOnboardingStep dedupes against the persisted FunnelStep and keys the event by userId, so a
-- step can land in a later session. Steps are a ladder: reaching one fills in any skipped before it, so only steps
-- every new player passes belong here (whether the first match was won is a custom event instead).
-- The analytics dashboard keys history by step name: never rename a live step. Renumbering also changes what a
-- saved FunnelStep means, so bump AnalyticsService's STORED_BASE with it to migrate saved players.

local OnboardingFunnel = {}

OnboardingFunnel.Started = 1
OnboardingFunnel.MatchStarted = 2
OnboardingFunnel.RollsShown = 3
OnboardingFunnel.RollsClaimed = 4
OnboardingFunnel.HintAim = 5
OnboardingFunnel.FirstShot = 6
OnboardingFunnel.MatchFinished = 7
OnboardingFunnel.LobbyShown = 8
OnboardingFunnel.GuideCrate = 9
OnboardingFunnel.GuideTanks = 10
OnboardingFunnel.GuideLevels = 11
OnboardingFunnel.GuideWeaponCrate = 12
OnboardingFunnel.GuideWeapons = 13
OnboardingFunnel.RematchStarted = 14
OnboardingFunnel.HintWeapon = 15
OnboardingFunnel.RematchWon = 16
OnboardingFunnel.TrainingComplete = 17
OnboardingFunnel.GuideBuyCrate = 18
OnboardingFunnel.QueueEntered = 19
OnboardingFunnel.InviteShown = 20

-- Reaching this step ends the funnel.
OnboardingFunnel.Final = OnboardingFunnel.InviteShown

OnboardingFunnel.Names = {
	[1] = "Started",
	[2] = "MatchStarted",
	[3] = "RollsShown",
	[4] = "RollsClaimed",
	[5] = "HintAim",
	[6] = "FirstShot",
	[7] = "MatchFinished",
	[8] = "LobbyShown",
	[9] = "GuideCrate",
	[10] = "GuideTanks",
	[11] = "GuideLevels",
	[12] = "GuideWeaponCrate",
	[13] = "GuideWeapons",
	[14] = "RematchStarted",
	[15] = "HintWeapon",
	[16] = "RematchWon",
	[17] = "TrainingComplete",
	[18] = "GuideBuyCrate",
	[19] = "QueueEntered",
	[20] = "InviteShown",
} :: { [number]: string }

function OnboardingFunnel.NameFor(step: number?): string
	local s = tonumber(step) or 0
	return OnboardingFunnel.Names[s] or ("Step" .. tostring(s))
end

return OnboardingFunnel
