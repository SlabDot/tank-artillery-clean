--!strict
--[[
	TutorialSteps: step numbers and names for the tutorial part of the onboarding funnel,
	shared by TutorialController, TutorialService and AnalyticsService.

	The steps are the first-session path from docs/ROADMAP.md: read the lobby, pick a class,
	queue, find a material, craft, reach the exit.

	A step fires when the player completes its action. Started is the exception: it fires
	when the tutorial begins. The dashboard keys history by step name, so never rename a
	live step.
--]]

local TutorialSteps = {}

-- Numbers must follow the order the player does the steps: TutorialService persists
-- Tutorial.Step as a high-water mark, so a step logged out of order blocks every lower one.
TutorialSteps.Started = 1
TutorialSteps.LobbyShown = 2
TutorialSteps.ClassPicked = 3
TutorialSteps.QueueEntered = 4
TutorialSteps.MatchStarted = 5
TutorialSteps.FirstMaterialPicked = 6
TutorialSteps.FirstCraft = 7
TutorialSteps.FirstEscape = 8

-- Reaching this step completes the tutorial (a backstop; the client also fires an
-- explicit { Type = "Complete" }).
TutorialSteps.Final = TutorialSteps.FirstEscape

-- 0 is not a funnel step; it exists for the drop-off log's label lookup.
local Names: { [number]: string } = {
	[0] = "NotStarted",
	[TutorialSteps.Started] = "Started",
	[TutorialSteps.LobbyShown] = "Lobby_Shown",
	[TutorialSteps.ClassPicked] = "Class_Picked",
	[TutorialSteps.QueueEntered] = "Queue_Entered",
	[TutorialSteps.MatchStarted] = "Match_Started",
	[TutorialSteps.FirstMaterialPicked] = "First_Material_Picked",
	[TutorialSteps.FirstCraft] = "First_Craft",
	[TutorialSteps.FirstEscape] = "First_Escape",
}

TutorialSteps.Names = Names

return TutorialSteps
