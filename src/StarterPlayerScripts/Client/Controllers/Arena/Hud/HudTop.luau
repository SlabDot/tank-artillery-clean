--!strict

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local ArenaContext = require("../View/ArenaContext")
local HudFx = require("./HudFx")
local HudState = require("./HudState")
local HudStyle = require("./HudStyle")
local HudTypes = require("./HudTypes")
local HudWidgets = require("./HudWidgets")

local NO_TIME = "--:--"
local COUNTDOWN_TITLE = "GET READY"
-- Whose turn it is pops up big in the middle as each turn starts, in that side's colour: gold for you, green for a
-- teammate, red for an enemy.
local CALLOUT = {
	Mine = { text = "YOUR TURN!", style = "TitleGold" },
	Ally = { text = "%s'S TURN", style = "TitleGreen" },
	Enemy = { text = "%s'S TURN", style = "Red" },
	PopScale = 0.4,
	PopSeconds = 0.3,
	HoldSeconds = 0.9,
	-- Clear space between the timer and the callout, in callout heights (room for the timer's "N LEFT").
	GapShare = 0.6,
	FadeSeconds = 0.3,
}
local HURRY = { At = RoundConfig.Turn.HurryAt, Text = "HURRY UP! %s LEFT", Style = "Red" }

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
	callout: TextLabel?,
	calloutScale: UIScale?,
} = {}
local calloutToken = 0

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
	local root = header:FindFirstAncestorWhichIsA("ScreenGui")
	local callout = root and root:FindFirstChild("turn_callout", true)
	if callout and callout:IsA("TextLabel") then
		callout.Visible = false
		ui.callout = callout
		ui.calloutScale = UiTheme.New("UIScale", { Name = "Pop" }, callout)
	end
end

local function sideOf(userId: number?): "Mine" | "Ally" | "Enemy"
	if userId == ArenaContext.MyId() then
		return "Mine"
	end
	local mine = ArenaContext.MyTank()
	local tank = if userId then ArenaContext.tanks[userId] else nil
	return if mine and tank and tank.team ~= 0 and tank.team == mine.team then "Ally" else "Enemy"
end

-- The timer is sized per device (bigger on touch), so the callout is placed under wherever it ended up.
local function placeCallout(label: TextLabel)
	local box, parent = ui.timerBox, label.Parent
	if not box or not parent or not parent:IsA("GuiObject") then
		return
	end
	local below = box.AbsolutePosition.Y + box.AbsoluteSize.Y - parent.AbsolutePosition.Y
	label.Position = UDim2.new(0.5, 0, 0, below + label.AbsoluteSize.Y * (0.5 + CALLOUT.GapShare))
end

-- In the first match the tutorial hint sits where the callout would, under the header.
local function hintShowing(): boolean
	local tutorial = Loader.FirstMatchController
	return tutorial ~= nil and tutorial:HintShowing()
end

local function popCallout(text: string, style: string)
	local label, scale = ui.callout, ui.calloutScale
	if not label or not scale or hintShowing() then
		return
	end
	placeCallout(label)
	label.Text = text
	TextStyle.Apply(label, style)
	local stroke = label:FindFirstChildOfClass("UIStroke")
	label.TextTransparency = 0
	if stroke then
		stroke.Transparency = 0
	end
	label.Visible = true
	scale.Scale = CALLOUT.PopScale
	UiTheme.Tween(scale, CALLOUT.PopSeconds, { Scale = 1 }, Enum.EasingStyle.Back)
	calloutToken += 1
	local token = calloutToken
	task.delay(CALLOUT.HoldSeconds, function()
		if token ~= calloutToken then
			return
		end
		UiTheme.Tween(label, CALLOUT.FadeSeconds, { TextTransparency = 1 })
		if stroke then
			UiTheme.Tween(stroke, CALLOUT.FadeSeconds, { Transparency = 1 })
		end
		task.delay(CALLOUT.FadeSeconds, function()
			if token == calloutToken then
				label.Visible = false
			end
		end)
	end)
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
	local tutorial = Loader.FirstMatchController
	local lesson = tutorial ~= nil and tutorial:InLesson()
	-- The tutorial's own hint says YOUR TURN where the callout would pop, a frame after the turn starts.
	local side = sideOf(HudState.activeUserId)
	-- A team turn names no one; a teammate who is out still reads their side's turn in green.
	if side ~= "Mine" and string.find(who, "^Your team's turn") then
		side = "Ally"
	end
	if changed("calloutWho", if isTurn then who else nil) and isTurn and not (lesson and side == "Mine") then
		local look = CALLOUT[side]
		popCallout(string.format(look.text, string.upper(string.match(who, "^(.+)'s turn$") or "")), look.style)
	end
	local hurry = not lesson
	if hurry and isTurn and view.myTurn and count and changed("hurryCount", count) and table.find(HURRY.At, count) then
		popCallout(string.format(HURRY.Text, Format.Clock(count)), HURRY.Style)
		Sfx.Play("Timer_Tick")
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
	-- The countdown giving way to the first turn is the match starting, which gets its own sound.
	local inCountdown = title == COUNTDOWN_TITLE
	local wasCountdown = HudState.cache.inCountdown == true
	if changed("inCountdown", inCountdown) and wasCountdown and not inCountdown then
		Sfx.Play("Match_Start")
	end
	if changed("myTurn", view.myTurn) and view.myTurn and view.alive then
		bounceTimer()
		Sfx.Play("Turn_Start")
	end
end

function HudTop.Reset()
	setUrgent(false)
	calloutToken += 1
	if ui.callout then
		ui.callout.Visible = false
	end
end

return HudTop
