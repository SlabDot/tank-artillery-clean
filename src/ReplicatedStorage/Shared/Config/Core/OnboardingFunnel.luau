--!strict
-- The new-player funnel, in the order a new player meets it: the first match against the Rookie Bot (its starter
-- rolls, the drive and aim hints, the first two shots), then the lobby guide as it is spread over their first lobby
-- visits (LobbyPaceConfig: a step whose button is still locked waits for more matches): open the level road and claim
-- the level-up crate, open the garage, equip its skin and close the garage; queue for and play their 2nd match; claim
-- the victory crate from the Supply Drop, open WEAPONS, upgrade its weapon and close it; play their 3rd match; claim
-- the first Beginner quests, buy a crate and see the Starter Pack; the guide's PLAY, that match finished, a nudge to
-- invite a friend, and the Daily Challenges. The open/close steps around each panel show where a visit loses them.
-- FirstMatchService logs every step.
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
OnboardingFunnel.SecondShot = 8
OnboardingFunnel.MatchFinished = 9
OnboardingFunnel.LobbyShown = 10
OnboardingFunnel.GuideCrateOpen = 11
OnboardingFunnel.GuideCrate = 12
OnboardingFunnel.GuideTanksOpen = 13
OnboardingFunnel.GuideTanks = 14
OnboardingFunnel.GuideTanksClosed = 15
OnboardingFunnel.SecondMatchQueued = 16
OnboardingFunnel.SecondMatchFinished = 17
OnboardingFunnel.GuideWeaponCrate = 18
OnboardingFunnel.GuideWeaponsOpen = 19
OnboardingFunnel.GuideWeapons = 20
OnboardingFunnel.GuideWeaponsClosed = 21
OnboardingFunnel.ThirdMatchFinished = 22
OnboardingFunnel.TrainingComplete = 23
OnboardingFunnel.GuideBuyCrate = 24
OnboardingFunnel.GuideStarterPack = 25
OnboardingFunnel.QueueEntered = 26
OnboardingFunnel.RealMatchFinished = 27
OnboardingFunnel.InviteShown = 28
OnboardingFunnel.GuideDaily = 29

-- Reaching this step ends the funnel.
OnboardingFunnel.Final = OnboardingFunnel.GuideDaily

-- Matches played in all (the tutorial match included) that pass a milestone, once the funnel step `after` is reached:
-- the guide pauses there until that many matches unlock the button its next step (`guideStep`) needs. They must
-- match LobbyPaceConfig (Unlocks of GuideSteps[guideStep]); FirstMatchService warns at startup when they do not.
OnboardingFunnel.MatchMilestones = {
	{
		step = OnboardingFunnel.SecondMatchFinished,
		after = OnboardingFunnel.GuideTanksClosed,
		matches = 2,
		guideStep = "WeaponCrate",
	},
	{
		step = OnboardingFunnel.ThirdMatchFinished,
		after = OnboardingFunnel.GuideWeaponsClosed,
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
	[8] = "SecondShot",
	[9] = "MatchFinished",
	[10] = "LobbyShown",
	[11] = "GuideCrateOpen",
	[12] = "GuideCrate",
	[13] = "GuideTanksOpen",
	[14] = "GuideTanks",
	[15] = "GuideTanksClosed",
	[16] = "SecondMatchQueued",
	[17] = "SecondMatchFinished",
	[18] = "GuideWeaponCrate",
	[19] = "GuideWeaponsOpen",
	[20] = "GuideWeapons",
	[21] = "GuideWeaponsClosed",
	[22] = "ThirdMatchFinished",
	[23] = "TrainingComplete",
	[24] = "GuideBuyCrate",
	[25] = "GuideStarterPack",
	[26] = "QueueEntered",
	[27] = "RealMatchFinished",
	[28] = "InviteShown",
	[29] = "GuideDaily",
} :: { [number]: string }

function OnboardingFunnel.NameFor(step: number?): string
	local s = tonumber(step) or 0
	return OnboardingFunnel.Names[s] or ("Step" .. tostring(s))
end

return OnboardingFunnel
