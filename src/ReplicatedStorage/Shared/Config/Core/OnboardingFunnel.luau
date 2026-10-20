--!strict
-- The new-player funnel, in the order a new player meets it: the first match against the Rookie Bot (its starter
-- rolls and their collect prompt, the drive hint, the aim hint shown and done, the first three shots and the bot's turn between them, the result screen), then the
-- lobby guide as it is spread over their first lobby visits (LobbyPaceConfig: a step whose button is still locked
-- waits for more matches): open the level road and claim the level-up crate, open the garage, equip its skin and close
-- the garage; open the Play menu, queue for and play their 2nd match; CLAIM the victory crate from the Supply Drop,
-- open WEAPONS, upgrade its weapon and close it; queue for and play their 3rd match; open QUESTS and claim the first
-- Beginner quests, open the shop, buy a crate and close it, see the Starter Pack; the guide's PLAY, that match
-- finished, a nudge to invite a friend, and the Daily Challenges. The open/close steps around each panel show where a
-- visit loses them (the level road and QUESTS close by themselves, so they have no close step).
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
OnboardingFunnel.RollsCollect = 4
OnboardingFunnel.RollsClaimed = 5
OnboardingFunnel.HintDrive = 6
OnboardingFunnel.AimShown = 7
OnboardingFunnel.HintAim = 8
OnboardingFunnel.FirstShot = 9
OnboardingFunnel.SecondTurn = 10
OnboardingFunnel.SecondShot = 11
OnboardingFunnel.ThirdShot = 12
OnboardingFunnel.MatchFinished = 13
OnboardingFunnel.ResultsShown = 14
OnboardingFunnel.LobbyShown = 15
OnboardingFunnel.GuideCrateOpen = 16
OnboardingFunnel.GuideCrate = 17
OnboardingFunnel.GuideTanksOpen = 18
OnboardingFunnel.GuideTanks = 19
OnboardingFunnel.GuideTanksClosed = 20
OnboardingFunnel.PlayMenuOpened = 21
OnboardingFunnel.SecondMatchQueued = 22
OnboardingFunnel.SecondMatchFinished = 23
OnboardingFunnel.GuideDropClaim = 24
OnboardingFunnel.GuideWeaponCrate = 25
OnboardingFunnel.GuideWeaponsOpen = 26
OnboardingFunnel.GuideWeapons = 27
OnboardingFunnel.GuideWeaponsClosed = 28
OnboardingFunnel.ThirdMatchQueued = 29
OnboardingFunnel.ThirdMatchFinished = 30
OnboardingFunnel.GuideQuestsOpen = 31
OnboardingFunnel.TrainingComplete = 32
OnboardingFunnel.GuideShopOpen = 33
OnboardingFunnel.GuideBuyCrate = 34
OnboardingFunnel.GuideShopClosed = 35
OnboardingFunnel.GuideStarterPackShown = 36
OnboardingFunnel.GuideStarterPack = 37
OnboardingFunnel.QueueEntered = 38
OnboardingFunnel.RealMatchFinished = 39
OnboardingFunnel.InviteShown = 40
OnboardingFunnel.GuideDaily = 41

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
	[4] = "RollsCollect",
	[5] = "RollsClaimed",
	[6] = "HintDrive",
	[7] = "AimShown",
	[8] = "HintAim",
	[9] = "FirstShot",
	[10] = "SecondTurn",
	[11] = "SecondShot",
	[12] = "ThirdShot",
	[13] = "MatchFinished",
	[14] = "ResultsShown",
	[15] = "LobbyShown",
	[16] = "GuideCrateOpen",
	[17] = "GuideCrate",
	[18] = "GuideTanksOpen",
	[19] = "GuideTanks",
	[20] = "GuideTanksClosed",
	[21] = "PlayMenuOpened",
	[22] = "SecondMatchQueued",
	[23] = "SecondMatchFinished",
	[24] = "GuideDropClaim",
	[25] = "GuideWeaponCrate",
	[26] = "GuideWeaponsOpen",
	[27] = "GuideWeapons",
	[28] = "GuideWeaponsClosed",
	[29] = "ThirdMatchQueued",
	[30] = "ThirdMatchFinished",
	[31] = "GuideQuestsOpen",
	[32] = "TrainingComplete",
	[33] = "GuideShopOpen",
	[34] = "GuideBuyCrate",
	[35] = "GuideShopClosed",
	[36] = "GuideStarterPackShown",
	[37] = "GuideStarterPack",
	[38] = "QueueEntered",
	[39] = "RealMatchFinished",
	[40] = "InviteShown",
	[41] = "GuideDaily",
} :: { [number]: string }

function OnboardingFunnel.NameFor(step: number?): string
	local s = tonumber(step) or 0
	return OnboardingFunnel.Names[s] or ("Step" .. tostring(s))
end

return OnboardingFunnel
