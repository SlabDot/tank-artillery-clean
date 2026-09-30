--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudScale = require(script.Parent.HudScale)
local HudState = require(script.Parent.HudState)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)
local HudWidgets = require(script.Parent.HudWidgets)

local Colors = UiTheme.Colors
local Palette = HudStyle.Palette
local Radius = HudStyle.Radius
local Timing = HudStyle.Timing
local Top = HudStyle.Top
local changed = HudState.Changed

local HudTop = {}

local ui: {
	whoLabel: TextLabel?,
	hintLabel: TextLabel?,
	timerBadge: Frame?,
	timerText: TextLabel?,
	timerPulse: UIScale?,
	timerTween: Tween?,
	turnBar: UiTheme.Bar?,
	windValue: TextLabel?,
	windWord: TextLabel?,
	windFill: Frame?,
	callout: Frame?,
	calloutPop: UIScale?,
	calloutTitle: TextLabel?,
	calloutStroke: UIStroke?,
	calloutSub: TextLabel?,
	spectate: Frame?,
	spectateLabel: TextLabel?,
} = {}
local calloutToken = 0

local function buildTimer(card: Frame)
	local size = UDim2.fromOffset(Top.TimerSize, Top.TimerSize)
	local badge = UiTheme.Frame(card, size, UDim2.fromOffset(6, 5), Colors.Ink)
	badge.Name = "Timer"
	UiTheme.Corner(badge, Radius.Round)
	UiTheme.Stroke(badge, Colors.Accent, 2, 0)
	ui.timerPulse = UiTheme.New("UIScale", { Name = "Pulse" }, badge)
	ui.timerText = UiTheme.Label(badge, { textSize = 20, font = UiTheme.TitleFont })
	ui.timerBadge = badge
end

local function buildTurnText(card: Frame)
	local textWidth = Top.Width - Top.WindWidth - Top.TimerSize - 26
	local left = Top.TimerSize + 14
	ui.whoLabel = UiTheme.Label(card, {
		name = "Who",
		size = UDim2.fromOffset(textWidth, 26),
		position = UDim2.fromOffset(left, 3),
		textSize = 22,
		font = UiTheme.TitleFont,
		align = Enum.TextXAlignment.Left,
	})
	ui.hintLabel = UiTheme.Label(card, {
		name = "Hint",
		size = UDim2.fromOffset(textWidth, 12),
		position = UDim2.fromOffset(left, 28),
		textSize = 11,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	local bar = UiTheme.Bar(card, Colors.Accent, UDim2.fromOffset(textWidth, 4), UDim2.fromOffset(left, 42))
	bar.label.Visible = false
	ui.turnBar = bar
end

local function buildWind(card: Frame)
	local width = Top.WindWidth
	local divider =
		UiTheme.Frame(card, UDim2.fromOffset(2, Top.Height - 14), UDim2.new(1, -width - 4, 0, 7), Palette.Black)
	divider.BackgroundTransparency = 0.6
	UiTheme.Label(card, {
		text = "WIND",
		size = UDim2.fromOffset(50, 12),
		position = UDim2.new(1, -width + 4, 0, 4),
		textSize = 10,
		font = Enum.Font.GothamBlack,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	ui.windWord = UiTheme.Label(card, {
		size = UDim2.fromOffset(60, 12),
		position = UDim2.new(1, -8, 0, 4),
		anchor = Vector2.new(1, 0),
		textSize = 10,
		font = UiTheme.BodyFont,
		align = Enum.TextXAlignment.Right,
	})
	local value = UiTheme.Label(card, {
		size = UDim2.fromOffset(width - 8, 22),
		position = UDim2.new(1, -width + 4, 0, 16),
		textSize = 20,
		font = UiTheme.TitleFont,
	})
	HudWidgets.TextStroke(value, 1, 0.6)
	ui.windValue = value
	local gauge = UiTheme.Frame(card, UDim2.fromOffset(width - 16, 5), UDim2.new(1, -width + 8, 0, 41), Colors.Ink)
	UiTheme.Corner(gauge, Radius.Round)
	local fill = UiTheme.Frame(gauge, UDim2.fromScale(0, 1), UDim2.fromScale(0.5, 0), Palette.White, "Fill")
	UiTheme.Corner(fill, Radius.Round)
	ui.windFill = fill
	local tick = UiTheme.Frame(gauge, UDim2.new(0, 2, 1, 4), UDim2.new(0.5, 0, 0, -2), Palette.White, "Centre")
	tick.AnchorPoint = Vector2.new(0.5, 0)
	tick.BackgroundTransparency = 0.4
end

local function buildTurnCard(host: Frame)
	local size = Vector2.new(Top.Width, Top.Height)
	local frame = HudScale.Holder(host, "Turn", size, UDim2.new(0.5, 0, 0, 6), Vector2.new(0.5, 0), "top")
	HudWidgets.Shadow(frame, UDim2.fromScale(1, 1), UDim2.new(), Radius.Cell)
	local card = HudWidgets.Panel(frame, "Card", UDim2.fromScale(1, 1), nil, Palette.Panel, Radius.Cell)
	HudWidgets.Gloss(card, Radius.Cell)
	buildTimer(card)
	buildTurnText(card)
	buildWind(card)
end

local function buildLeave(host: Frame)
	local position = UDim2.new(1, -HudStyle.Edge, 0, 6)
	local frame = HudScale.Holder(host, "Leave", Top.LeaveSize, position, Vector2.new(1, 0), "top")
	local spec = { name = "Leave", text = "✕  Leave", color = Palette.Leave, textSize = 15 }
	local btn = HudWidgets.MakeButton(frame, spec)
	HudWidgets.OnClick(btn, function()
		local current = HudState.handlers
		if current then
			current.leave()
		end
	end)
end

local function buildCallout(host: Frame)
	local position = UDim2.fromScale(0.5, 0.36)
	local frame = HudScale.Holder(host, "Callout", Top.CalloutSize, position, Vector2.new(0.5, 0.5), "base")
	frame.Visible = false
	local inner = UiTheme.Frame(frame, UDim2.fromScale(1, 1), nil, nil, "Inner")
	inner.BackgroundTransparency = 1
	ui.calloutPop = UiTheme.New("UIScale", { Name = "Pop" }, inner)
	local title = UiTheme.Label(inner, {
		text = "YOUR TURN!",
		size = UDim2.new(1, 0, 0, 70),
		textSize = 58,
		font = UiTheme.TitleFont,
		color = Colors.Accent,
	})
	ui.calloutStroke = HudWidgets.TextStroke(title, 3, 0)
	ui.calloutTitle = title
	local sub = UiTheme.Label(inner, {
		text = "Drag from your tank to aim",
		size = UDim2.new(1, 0, 0, 24),
		position = UDim2.fromOffset(0, 72),
		textSize = 18,
	})
	HudWidgets.TextStroke(sub, 2, 0.2)
	ui.calloutSub = sub
	ui.callout = frame
end

local function buildSpectate(host: Frame)
	local position = UDim2.new(0.5, 0, 1, -HudStyle.Edge)
	local frame = HudScale.Holder(host, "Spectate", Top.SpectateSize, position, Vector2.new(0.5, 1), "base")
	frame.Visible = false
	local card = HudWidgets.Panel(frame, "Card", UDim2.fromScale(1, 1), nil, Palette.Panel, Radius.Round)
	ui.spectateLabel = UiTheme.Label(card, { textSize = 15, color = Colors.Muted })
	ui.spectate = frame
end

function HudTop.Build(host: Frame)
	buildTurnCard(host)
	buildLeave(host)
end

function HudTop.BuildOverlays(host: Frame)
	buildCallout(host)
	buildSpectate(host)
end

local function playCallout()
	local frame, pop, title, stroke, sub = ui.callout, ui.calloutPop, ui.calloutTitle, ui.calloutStroke, ui.calloutSub
	if not frame or not pop or not title or not stroke or not sub then
		return
	end
	calloutToken += 1
	local token = calloutToken
	frame.Visible = true
	pop.Scale = 0.4
	title.TextTransparency, stroke.Transparency, sub.TextTransparency = 1, 1, 1
	UiTheme.Tween(pop, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
	UiTheme.Tween(title, 0.2, { TextTransparency = 0 })
	UiTheme.Tween(stroke, 0.2, { Transparency = 0 })
	UiTheme.Tween(sub, 0.3, { TextTransparency = 0 })
	task.delay(Timing.CalloutSeconds, function()
		if calloutToken ~= token then
			return
		end
		UiTheme.Tween(pop, 0.3, { Scale = 1.15 })
		UiTheme.Tween(title, 0.3, { TextTransparency = 1 })
		UiTheme.Tween(stroke, 0.3, { Transparency = 1 })
		UiTheme.Tween(sub, 0.3, { TextTransparency = 1 })
		task.delay(0.3, function()
			if calloutToken == token then
				frame.Visible = false
			end
		end)
	end)
end

local function hideCallout()
	calloutToken += 1
	if ui.callout then
		ui.callout.Visible = false
	end
end

local function setUrgent(urgent: boolean)
	if ui.timerTween then
		ui.timerTween:Cancel()
		ui.timerTween = nil
	end
	local badge, scale = ui.timerBadge, ui.timerPulse
	if not badge or not scale then
		return
	end
	scale.Scale = 1
	badge.BackgroundColor3 = if urgent then Palette.HealthLow else Colors.Ink
	local stroke = badge:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = if urgent then Palette.White else Colors.Accent
	end
	if ui.turnBar then
		ui.turnBar.fill.BackgroundColor3 = if urgent then Palette.HealthLow else Colors.Accent
	end
	if urgent then
		ui.timerTween = HudWidgets.Pulse(scale, 0.35, { Scale = 1.14 })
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

local function paintTimer(count: number?)
	if changed("hasTimer", count ~= nil) then
		local shift = if count then Top.TimerSize + 14 else 12
		if ui.timerBadge then
			ui.timerBadge.Visible = count ~= nil
		end
		local bar = ui.turnBar
		for _, item: GuiObject? in { ui.whoLabel :: GuiObject?, ui.hintLabel, bar and bar.root } do
			if item then
				item.Position = UDim2.fromOffset(shift, item.Position.Y.Offset)
			end
		end
	end
	if ui.timerText and count then
		HudWidgets.SetText(ui.timerText, tostring(count))
	end
end

local function paintTurnBar(fraction: number)
	local bar = ui.turnBar
	if not bar then
		return
	end
	local step = math.floor(math.clamp(fraction, 0, 1) * Timing.TurnBarSteps + 0.5)
	if changed("turnStep", step) then
		UiTheme.SetBar(bar, step / Timing.TurnBarSteps)
		bar.root.Visible = step > 0
	end
end

function HudTop.PaintTurn(view: HudTypes.View)
	local who, seconds = string.match(view.banner, "^(.-) · (%d+)s$")
	local title = who or view.banner
	local count = if seconds then tonumber(seconds) else nil
	local whoLabel, hintLabel = ui.whoLabel, ui.hintLabel
	if changed("who", title) or changed("myTurnWho", view.myTurn) then
		HudState.activeUserId = resolveActive(view, title)
		if whoLabel then
			whoLabel.Text = title
		end
	end
	if whoLabel and changed("whoColor", view.myTurn) then
		whoLabel.TextColor3 = if view.myTurn then Colors.Accent else Colors.Text
	end
	paintTimer(count)
	if hintLabel and changed("hint", view.myTurn) then
		hintLabel.Text = if not view.myTurn
			then ""
			elseif HudState.keyboard then "Drag from your tank to aim  ·  Space to fire"
			else "Drag from your tank to aim"
	end
	paintTurnBar(view.turnFraction)
	local urgent = count ~= nil and (count <= Timing.UrgentSeconds or view.turnFraction < Timing.UrgentFraction)
	if changed("urgent", urgent) then
		setUrgent(urgent)
	end
	if changed("myTurn", view.myTurn) then
		if view.myTurn and view.alive then
			playCallout()
		else
			hideCallout()
		end
	end
end

function HudTop.PaintWind(wind: number)
	local value, word, fill = ui.windValue, ui.windWord, ui.windFill
	if not value or not word or not fill then
		return
	end
	local strength = math.floor(math.abs(wind) + 0.5)
	local signed = if wind < 0 then -strength else strength
	if not changed("wind", signed) then
		return
	end
	local step = HudStyle.WindSteps[1]
	for _, candidate in HudStyle.WindSteps do
		if strength >= candidate.at then
			step = candidate
		end
	end
	word.Text = step.word
	word.TextColor3 = step.color
	value.TextColor3 = step.color
	fill.BackgroundColor3 = step.color
	local reach = math.clamp(strength / ArenaConfig.WindMax, 0, 1) * 0.5
	fill.AnchorPoint = Vector2.new(if signed < 0 then 1 else 0, 0)
	fill.Size = UDim2.fromScale(reach, 1)
	if strength == 0 then
		value.Text = "0"
		return
	end
	local arrows = math.clamp(math.ceil(strength / ArenaConfig.WindMax * Timing.WindArrows), 1, Timing.WindArrows)
	local glyphs = string.rep(if signed > 0 then "▶" else "◀", arrows)
	value.Text = if signed > 0 then `{strength} {glyphs}` else `{glyphs} {strength}`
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
	hideCallout()
end

return HudTop
