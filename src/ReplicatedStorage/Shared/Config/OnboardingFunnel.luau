--!strict
-- The new-player funnel: joined, lobby shown, queue entered, match started, first shot, first win.
-- AnalyticsService:LogOnboardingStep dedupes against the persisted FunnelStep and keys the event
-- by userId, so a step can land in a later session.
-- The analytics dashboard keys history by step name: renumber freely, never rename a live step.

local OnboardingFunnel = {}

OnboardingFunnel.Started = 1
OnboardingFunnel.LobbyShown = 2
OnboardingFunnel.QueueEntered = 3
OnboardingFunnel.MatchStarted = 4
OnboardingFunnel.FirstShot = 5
OnboardingFunnel.FirstWin = 6

-- Reaching this step ends the funnel.
OnboardingFunnel.Final = OnboardingFunnel.FirstWin

OnboardingFunnel.Names = {
	[1] = "Started",
	[2] = "LobbyShown",
	[3] = "QueueEntered",
	[4] = "MatchStarted",
	[5] = "FirstShot",
	[6] = "FirstWin",
} :: { [number]: string }

function OnboardingFunnel.NameFor(step: number?): string
	local s = tonumber(step) or 0
	return OnboardingFunnel.Names[s] or ("Step" .. tostring(s))
end

return OnboardingFunnel
