--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudFx = require(script.Parent.HudFx)
local HudScale = require(script.Parent.HudScale)
local HudState = require(script.Parent.HudState)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)
local HudWidgets = require(script.Parent.HudWidgets)

local NO_TIME = "--:--"

local Colors = UiTheme.Colors
local Palette = HudStyle.Palette
local Radius = HudStyle.Radius
local Timing = HudStyle.Timing
local Overlay = HudStyle.Overlay
local changed = HudState.Changed

local HudTop = {}

local ui: {
	timeText: TextLabel?,
	timeColor: Color3?,
	turnText: TextLabel?,
	timerBox: GuiObject?,
	timerPulse: UIScale?,
	spectate: Frame?,
	spectateLabel: TextLabel?,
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

local function buildSpectate(host: Frame)
	local position = UDim2.new(0.5, 0, 1, -HudStyle.Edge)
	local frame = HudScale.Holder(host, "Spectate", Overlay.SpectateSize, position, Vector2.new(0.5, 1))
	frame.Visible = false
	local card = HudWidgets.Panel(frame, "Card", UDim2.fromScale(1, 1), nil, Palette.Panel, Radius.Round)
	ui.spectateLabel = UiTheme.Label(card, { textSize = 15, color = Colors.Muted })
	ui.spectate = frame
end

function HudTop.BuildOverlays(host: Frame)
	buildSpectate(host)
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
		return banner, "GET READY", tonumber(countdown), false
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
	end
	if changed("myTurn", view.myTurn) and view.myTurn and view.alive then
		bounceTimer()
	end
end

function HudTop.SetSpectating(spectating: boolean, participant: boolean)
	local frame, label = ui.spectate, ui.spectateLabel
	if frame and label then
		frame.Visible = spectating
		label.Text = if participant then "Your tank was destroyed  ·  spectating" else "Spectating"
	end
end

function HudTop.Reset()
	setUrgent(false)
end

return HudTop
