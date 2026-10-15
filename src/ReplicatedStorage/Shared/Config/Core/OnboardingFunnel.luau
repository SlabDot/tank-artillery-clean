--!strict
-- The new-player funnel, in the order a new player meets it: the first match against the Rookie Bot (its starter
-- rolls, the drive and aim hints, the first shot), then the lobby guide as it is spread over their first lobby visits
-- (LobbyPaceConfig: a step whose button is still locked waits for more matches): claim the level-up crate and equip
-- its skin; play their 2nd match; claim the victory crate from the Supply Drop and upgrade its weapon; play their 3rd
-- match; claim the first Beginner quests, buy a crate and see the Starter Pack; the guide's PLAY, that match finished,
-- a nudge to invite a friend, and the Daily Challenges. FirstMatchService logs every step.
-- AnalyticsService:LogOnboardingStep dedupes against the persisted FunnelStep and keys the event by userId, so a
-- step can land in a later session. Steps are a ladder: reaching one fills in any skipped before it, so only steps
-- every new player passes belong here (whether the first match was won, or a crate was really bought, is a custom
-- event instead). The match milestones are logged once the guide steps before them are done, so a player who goes
-- off to play before finishing a visit's steps is counted when they come back.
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
OnboardingFunnel.SecondMatchFinished = 12
OnboardingFunnel.GuideWeaponCrate = 13
OnboardingFunnel.GuideWeapons = 14
OnboardingFunnel.ThirdMatchFinished = 15
OnboardingFunnel.TrainingComplete = 16
OnboardingFunnel.GuideBuyCrate = 17
OnboardingFunnel.GuideStarterPack = 18
OnboardingFunnel.QueueEntered = 19
OnboardingFunnel.RealMatchFinished = 20
OnboardingFunnel.InviteShown = 21
OnboardingFunnel.GuideDaily = 22

-- Reaching this step ends the funnel.
OnboardingFunnel.Final = OnboardingFunnel.GuideDaily

-- Matches played in all (the tutorial match included) that pass a milestone, once the funnel step `after` is reached:
-- the guide pauses there until that many matches unlock the button its next step (`guideStep`) needs. They must
-- match LobbyPaceConfig (Unlocks of GuideSteps[guideStep]); FirstMatchService warns at startup when they do not.
OnboardingFunnel.MatchMilestones = {
	{
		step = OnboardingFunnel.SecondMatchFinished,
		after = OnboardingFunnel.GuideTanks,
		matches = 2,
		guideStep = "WeaponCrate",
	},
	{
		step = OnboardingFunnel.ThirdMatchFinished,
		after = OnboardingFunnel.GuideWeapons,
		matches = 3,
		guideStep = "Complete",
	},
} :: { { step: number, after: number, matches: number, guideStep: string } }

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
	[12] = "SecondMatchFinished",
	[13] = "GuideWeaponCrate",
	[14] = "GuideWeapons",
	[15] = "ThirdMatchFinished",
	[16] = "TrainingComplete",
	[17] = "GuideBuyCrate",
	[18] = "GuideStarterPack",
	[19] = "QueueEntered",
	[20] = "RealMatchFinished",
	[21] = "InviteShown",
	[22] = "GuideDaily",
} :: { [number]: string }

function OnboardingFunnel.NameFor(step: number?): string
	local s = tonumber(step) or 0
	return OnboardingFunnel.Names[s] or ("Step" .. tostring(s))
end

return OnboardingFunnel
