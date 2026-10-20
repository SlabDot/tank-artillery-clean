--!strict

-- A new player meets one new idea per match after the first (MatchTipsController): a short tip in the first match's
-- hint on their first turn, ringing the HUD part it is about without dimming the battlefield. `keys` is for a mouse and
-- keyboard, `touch` for a touch screen and `pad` for a gamepad; a missing one falls back to `keys`. `target` is a path
-- under the MatchHud ScreenGui; a tip about something that is only read, not pressed (the last shot's mark), has
-- none, since a ring made players tap it. `afterShot` holds a tip back to the player's second turn, for one about what
-- their first shot left behind. Keep them to a few words: a long tip mid-match went unread.
export type Tip = { title: string, keys: string?, touch: string?, pad: string?, target: string?, afterShot: boolean? }

local MatchTipsConfig = {}

-- Keyed by matches already played (the tutorial match counts), so [1] shows in the second match.
MatchTipsConfig.Tips = {
	[1] = {
		title = "CHECK THE X!",
		keys = "Too short? More power. Too far? Less",
		afterShot = true,
	},
	[2] = {
		title = "SWITCH WEAPONS!",
		keys = "Click your weapon",
		touch = "Tap your weapon",
		pad = "Press Y",
		target = "HUD_1/Container_Bottom/Battle_HUD/weapon_button",
	},
	[3] = {
		title = "DRIVE CLOSER!",
		keys = "A / D to move",
		touch = "Hold the arrows",
		pad = "Left stick",
		target = "HUD_1/Container_Bottom/Battle_HUD/fuel_bar",
	},
} :: { [number]: Tip }

-- One-off tips for what a newer player meets for the first time, while they have played fewer than
-- FirstTimeUntilMatches; never in a match that already showed a tip.
MatchTipsConfig.FirstTimeUntilMatches = 6
MatchTipsConfig.FirstTime = {
	LowFuel = {
		title = "OUT OF FUEL?",
		keys = "It refills next turn",
		target = "HUD_1/Container_Bottom/Battle_HUD/fuel_bar",
	},
	LimitedAmmo = {
		title = "LIMITED SHOTS",
		keys = "The number shows how many are left",
		target = "HUD_1/Container_Bottom/Battle_HUD/weapon_button",
	},
} :: { [string]: Tip }
-- LowFuel shows once fuel on the player's turn drops to this share of full.
MatchTipsConfig.LowFuelShare = 0.2

-- A tip waits this long into the player's turn, shows this long (a tap hides it sooner), and is never shown over a
-- menu (UiFocus).
MatchTipsConfig.TurnSettleSeconds = 1
MatchTipsConfig.ShowSeconds = 4.5

return MatchTipsConfig
