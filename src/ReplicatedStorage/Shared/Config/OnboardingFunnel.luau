--!strict
-- The new-player funnel, in the order a new player meets it: the first match against the Rookie Bot (its starter
-- rolls and first-turn hints), then back to the lobby and into a real queue. FirstMatchService logs every step.
-- AnalyticsService:LogOnboardingStep dedupes against the persisted FunnelStep and keys the event by userId, so a
-- step can land in a later session. Steps are a ladder: reaching one fills in any skipped before it, so only steps
-- every new player passes belong here (whether the first match was won is a custom event instead).
-- The analytics dashboard keys history by step name: renumber freely, never rename a live step.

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
OnboardingFunnel.QueueEntered = 11

-- Reaching this step ends the funnel.
OnboardingFunnel.Final = OnboardingFunnel.QueueEntered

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
	[11] = "QueueEntered",
} :: { [number]: string }

function OnboardingFunnel.NameFor(step: number?): string
	local s = tonumber(step) or 0
	return OnboardingFunnel.Names[s] or ("Step" .. tostring(s))
end

return OnboardingFunnel
