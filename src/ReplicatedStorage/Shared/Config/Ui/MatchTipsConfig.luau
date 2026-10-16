--!strict

-- A new player meets one new idea per match after the first (MatchTipsController): a short tip in the first match's
-- hint on their first turn, ringing the HUD part it is about without dimming the battlefield. `keys` is for a mouse and
-- keyboard, `touch` for a touch screen and `pad` for a gamepad; a missing one falls back to `keys`. `target` is a path
-- under the MatchHud ScreenGui; a tip about something that is only read, not pressed (the last shot's mark), has
-- none, since a ring made players tap it.
export type Tip = { title: string, keys: string?, touch: string?, pad: string?, target: string? }

local MatchTipsConfig = {}

-- Keyed by matches already played (the tutorial match counts), so [1] shows in the second match.
MatchTipsConfig.Tips = {
	[1] = {
		title = "AIM FROM YOUR LAST SHOT!",
		keys = "The X marks where it landed. Short? Add power. Long? Take some off",
	},
	[2] = {
		title = "SWITCH WEAPONS!",
		keys = "Click your inventory to pick one. Each blasts differently",
		touch = "Tap your inventory to pick one. Each blasts differently",
		pad = "Press Y to pick one. Each blasts differently",
		target = "HUD_1/Container_Bottom/Battle_HUD/inventory_button",
	},
	[3] = {
		title = "DRIVE FOR A BETTER SHOT!",
		keys = "A / D to move. Fuel refills every turn",
		touch = "Hold the arrows to move. Fuel refills every turn",
		pad = "Left stick to move. Fuel refills every turn",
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
