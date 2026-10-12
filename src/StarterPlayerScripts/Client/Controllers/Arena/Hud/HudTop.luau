--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local Sfx = require(ReplicatedStorage.Shared.Util.Ui.Sfx)
local UiTheme = require(ReplicatedStorage.Shared.Util.Ui.UiTheme)
local HudFx = require(script.Parent:WaitForChild("HudFx"))
local HudState = require(script.Parent:WaitForChild("HudState"))
local HudStyle = require(script.Parent:WaitForChild("HudStyle"))
local HudTypes = require(script.Parent:WaitForChild("HudTypes"))
local HudWidgets = require(script.Parent:WaitForChild("HudWidgets"))

local NO_TIME = "--:--"
local COUNTDOWN_TITLE = "GET READY"

local Palette = HudStyle.Palette
local Timing = HudStyle.Timing
local changed = HudState.Changed

local HudTop = {}

local ui: {
	timeText: TextLabel?,
	timeColor: Color3?,
	turnText: TextLabel?,
	timerBox: GuiObject?,
	timerPulse: UIScale?,
} = {}

function HudTop.Bind(header: Instance)
	local timeLabel = HudWidgets.Find(header, "time_label")
	if not timeLabel then
		return
	end
	ui.timeText = HudWidgets.Find(timeLabel, "time_text")
	ui.turnText = HudWidgets.Find(timeLabel, "turn_text")
	ui.timeColor = ui.timeText and ui.timeText.TextColor3
	ui.timerBox = timeLabel
	ui.timerPulse = UiTheme.New("UIScale", { Name = "Pulse" }, timeLabel)
end

local function bounceTimer()
	local scale = ui.timerPulse
	if not scale then
		return
	end
	scale.Scale = Timing.TurnBounceScale
	UiTheme.Tween(scale, Timing.TurnBounceSeconds, { Scale = 1 }, Enum.EasingStyle.Back)
end

local function setUrgent(urgent: boolean)
	local text = ui.timeText
	if text and ui.timeColor then
		text.TextColor3 = if urgent then Palette.HealthLow else ui.timeColor
	end
end

-- One sharp pop of the number per second in the last seconds, plus a jolt of the box near zero.
local function tick(count: number)
	local motion = HudStyle.Motion
	if ui.timeText then
		HudFx.Punch(ui.timeText, motion.TickPunch)
	end
	if ui.timerBox and count <= motion.TickJoltFrom then
		HudFx.Wiggle(ui.timerBox, motion.TickJolt)
	end
end

local function resolveActive(view: HudTypes.View, who: string): number?
	if view.myTurn then
		return view.meUserId
	end
	local name = string.match(who, "^(.+)'s turn$")
	if not name then
		return nil
	end
	for _, row in view.rows do
		if row.name == name then
			return row.userId
		end
	end
	return nil
end

local function readBanner(banner: string): (string, string, number?, boolean)
	local who, seconds = string.match(banner, "^(.-) · (%d+)s$")
	if who and seconds then
		return who, string.upper(who), tonumber(seconds), true
	end
	local countdown = string.match(banner, "^Starting in (%d+)$")
	if countdown then
		return banner, COUNTDOWN_TITLE, tonumber(countdown), false
	end
	return banner, string.upper(banner), nil, false
end

function HudTop.PaintTurn(view: HudTypes.View)
	local who, title, count, isTurn = readBanner(view.banner)
	if changed("who", who) or changed("myTurnWho", view.myTurn) then
		HudState.activeUserId = resolveActive(view, who)
	end
	if ui.turnText then
		HudWidgets.SetText(ui.turnText, title)
	end
	if ui.timeText then
		HudWidgets.SetText(ui.timeText, if count then string.format("%02d:%02d", count // 60, count % 60) else NO_TIME)
	end
	local urgent = isTurn and count ~= nil and count <= Timing.UrgentSeconds
	if changed("urgent", urgent) then
		setUrgent(urgent)
	end
	if urgent and count and changed("tick", count) then
		tick(count)
		if view.myTurn then
			Sfx.Play("Timer_Tick")
		end
	end
	-- The round countdown runs under the match-start splash, which keeps its own time; beeping there is off-beat.
	local versus = Loader.VersusController
	local splash = versus ~= nil and versus:IsShowing()
	if title == COUNTDOWN_TITLE and count and changed("countdown", count) and not splash then
		Sfx.Play("Countdown_Beep")
	end
	if changed("myTurn", view.myTurn) and view.myTurn and view.alive then
		bounceTimer()
		Sfx.Play("Turn_Start")
	end
end

function HudTop.Reset()
	setUrgent(false)
end

return HudTop
