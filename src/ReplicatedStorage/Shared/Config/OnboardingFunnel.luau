--!strict
-- The new-player funnel, in the order a new player meets it: the first match against the Rookie Bot (its starter
-- rolls and first-turn hints), then the lobby guide (open the level-up crate, equip its skin, the level road), a
-- rematch against the bot, its weapon crate and an upgrade, the training chest spent on a crate, a real queue, and
-- after that first real match a nudge to invite a friend. FirstMatchService logs every step.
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
OnboardingFunnel.HintDrive = 5
OnboardingFunnel.HintAim = 6
OnboardingFunnel.HintWeapon = 7
OnboardingFunnel.FirstShot = 8
OnboardingFunnel.MatchFinished = 9
OnboardingFunnel.LobbyShown = 10
OnboardingFunnel.GuideCrate = 11
OnboardingFunnel.GuideTanks = 12
OnboardingFunnel.GuideLevels = 13
OnboardingFunnel.RematchStarted = 14
OnboardingFunnel.RematchWon = 15
OnboardingFunnel.GuideWeaponCrate = 16
OnboardingFunnel.GuideWeapons = 17
OnboardingFunnel.TrainingComplete = 18
OnboardingFunnel.GuideBuyCrate = 19
OnboardingFunnel.QueueEntered = 20
OnboardingFunnel.InviteShown = 21

-- Reaching this step ends the funnel.
OnboardingFunnel.Final = OnboardingFunnel.InviteShown

OnboardingFunnel.Names = {
	[1] = "Started",
	[2] = "MatchStarted",
	[3] = "RollsShown",
	[4] = "RollsClaimed",
	[5] = "HintDrive",
	[6] = "HintAim",
	[7] = "HintWeapon",
	[8] = "FirstShot",
	[9] = "MatchFinished",
	[10] = "LobbyShown",
	[11] = "GuideCrate",
	[12] = "GuideTanks",
	[13] = "GuideLevels",
	[14] = "RematchStarted",
	[15] = "RematchWon",
	[16] = "GuideWeaponCrate",
	[17] = "GuideWeapons",
	[18] = "TrainingComplete",
	[19] = "GuideBuyCrate",
	[20] = "QueueEntered",
	[21] = "InviteShown",
} :: { [number]: string }

function OnboardingFunnel.NameFor(step: number?): string
	local s = tonumber(step) or 0
	return OnboardingFunnel.Names[s] or ("Step" .. tostring(s))
end

return OnboardingFunnel
