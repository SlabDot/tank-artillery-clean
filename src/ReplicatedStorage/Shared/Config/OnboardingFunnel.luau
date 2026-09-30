--!strict
--[[
	OnboardingFunnel: the new-player funnel from docs/ROADMAP.md — joined, lobby shown,
	queue entered, match started, first material, first craft, first escape. Every step is
	re-exported from TutorialSteps so the two can't drift.

	A step can land in a later session, so AnalyticsService:LogOnboardingStep dedupes
	against the persisted profile field FunnelStep and keys the event by userId.

	The analytics dashboard keys history by step name: renumber freely, never rename a live step.
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TutorialSteps = require(ReplicatedStorage.Shared.Config.TutorialSteps)

local OnboardingFunnel = {}

OnboardingFunnel.Started = TutorialSteps.Started
OnboardingFunnel.LobbyShown = TutorialSteps.LobbyShown
OnboardingFunnel.ClassPicked = TutorialSteps.ClassPicked
OnboardingFunnel.QueueEntered = TutorialSteps.QueueEntered
OnboardingFunnel.MatchStarted = TutorialSteps.MatchStarted
OnboardingFunnel.FirstMaterialPicked = TutorialSteps.FirstMaterialPicked
OnboardingFunnel.FirstCraft = TutorialSteps.FirstCraft
OnboardingFunnel.FirstEscape = TutorialSteps.FirstEscape

-- Reaching this step ends the funnel.
OnboardingFunnel.Final = OnboardingFunnel.FirstEscape

-- Steps at or below this are driven by the tutorial overlay; above it, by gameplay services.
OnboardingFunnel.TutorialFinal = TutorialSteps.Final

OnboardingFunnel.Names = TutorialSteps.Names

function OnboardingFunnel.NameFor(step: number?): string
	local s = tonumber(step) or 0
	return OnboardingFunnel.Names[s] or ("Step" .. tostring(s))
end

return OnboardingFunnel
