--!strict
-- The new-player funnel, in the order a new player meets it: the first match against the Rookie Bot (its starter
-- rolls, the drive and aim hints, the first shot), then the lobby guide (claim the level-up crate on the level road,
-- equip its skin, claim the victory crate from the Supply Drop, upgrade its weapon, claim the first Beginner quests,
-- spend their Medals on a crate), a real queue, that first real match finished (where most new players are lost or
-- kept), and then a nudge to invite a friend. FirstMatchService logs every step.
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
OnboardingFunnel.FirstShot = 7
OnboardingFunnel.MatchFinished = 8
OnboardingFunnel.LobbyShown = 9
OnboardingFunnel.GuideCrate = 10
OnboardingFunnel.GuideTanks = 11
OnboardingFunnel.GuideWeaponCrate = 12
OnboardingFunnel.GuideWeapons = 13
OnboardingFunnel.TrainingComplete = 14
OnboardingFunnel.GuideBuyCrate = 15
OnboardingFunnel.QueueEntered = 16
OnboardingFunnel.RealMatchFinished = 17
OnboardingFunnel.InviteShown = 18

-- Reaching this step ends the funnel.
OnboardingFunnel.Final = OnboardingFunnel.InviteShown

OnboardingFunnel.Names = {
	[1] = "Started",
	[2] = "MatchStarted",
	[3] = "RollsShown",
	[4] = "RollsClaimed",
	[5] = "HintDrive",
	[6] = "HintAim",
	[7] = "FirstShot",
	[8] = "MatchFinished",
	[9] = "LobbyShown",
	[10] = "GuideCrate",
	[11] = "GuideTanks",
	[12] = "GuideWeaponCrate",
	[13] = "GuideWeapons",
	[14] = "TrainingComplete",
	[15] = "GuideBuyCrate",
	[16] = "QueueEntered",
	[17] = "RealMatchFinished",
	[18] = "InviteShown",
} :: { [number]: string }

function OnboardingFunnel.NameFor(step: number?): string
	local s = tonumber(step) or 0
	return OnboardingFunnel.Names[s] or ("Step" .. tostring(s))
end

return OnboardingFunnel
