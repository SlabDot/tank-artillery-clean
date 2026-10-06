--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local QuipConfig = require(ReplicatedStorage.Shared.Config.QuipConfig)
local ResultsConfig = require(ReplicatedStorage.Shared.Config.ResultsConfig)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local GameModes = require(ReplicatedStorage.Shared.Util.GameModes)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local RoundResult = Packet("RoundResult")
local RoundState = Packet("RoundState")
local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")
local JoinQueue = Packet("JoinQueue")

local Colors = UiTheme.Colors

local TITLE_COLORS: { [string]: Color3 } = {
	Won = Colors.Accent,
	Lost = Colors.Bad,
	Draw = Colors.Muted,
	Abandoned = Colors.Muted,
}
local STATS = {
	{ key = "currency", label = "Medals", icon = "🏅" },
	{ key = "xp", label = "Tank XP", icon = "⭐" },
	{ key = "damage", label = "Damage", icon = "💥" },
	{ key = "kills", label = "Kills", icon = "🎯" },
}
local RESULT_SOUNDS: { [string]: string } = {
	Won = "Match_Win",
	Lost = "Match_Lose",
}
local REPAINT_SECONDS = 0.25
local POP_SECONDS = 0.35
local STAT_STAGGER = 0.12
local AWARD_ROW_HEIGHT = 28
local AWARDS_HEIGHT = AWARD_ROW_HEIGHT * QuipConfig.Awards.Max
local AWARDS_SHIFT = AWARDS_HEIGHT + 8
-- The authored XP bar masks (UIGradient transparency) turn clear here, so Offset = fill - MASK_EDGE.
local MASK_EDGE = 0.496
local XP_BAR = "ProgressBar/barbkg"
local SPLASHES: { [string]: { gui: string, root: string, level: { string } } } = {
	Won = { gui = "MatchRoundWon", root = "Round_Won", level = { "Background", "level_icon", "Number_label" } },
	Lost = { gui = "MatchRoundLost", root = "Round_Lost", level = { "Background", "level_image", "number_text" } },
}

type Splash = { root: GuiObject, pop: UIScale, level: TextLabel?, mask: UIGradient?, xpText: TextLabel? }

local ResultsController = {}

local janitor = Janitor.new()
local root: Frame? = nil
local pop: UIScale? = nil
local titleLabel: TextLabel? = nil
local quoteLabel: TextLabel? = nil
local modeLabel: TextLabel? = nil
local timerLabel: TextLabel? = nil
local playAgain: TextButton? = nil
local statValues: { [string]: TextLabel } = {}
local awardRows: { { title: TextLabel, winner: TextLabel } } = {}
local splashes: { [string]: Splash } = {}
local splashToken = 0

local endingTimer: TimerKit.Timer? = nil
local resultMode: string = RoundConfig.DefaultMode
local wantsQueue = false
local queued = false
local queueSize = 0

local function resultKey(data: { [string]: any }): string
	local outcome = data.outcome
	if outcome == "Abandoned" or outcome == "Draw" then
		return outcome
	end
	local userId = Players.LocalPlayer.UserId
	if type(data.winnerTeam) == "number" and type(data.team) == "number" and data.team > 0 then
		return if data.winnerTeam == data.team then "Won" else "Lost"
	end
	if type(data.winnerUserId) == "number" then
		return if data.winnerUserId == userId then "Won" else "Lost"
	end
	return if data.status == "Alive" then "Won" else "Lost"
end

local function modeText(data: { [string]: any }): string
	local name = GameModes.Name(data.mode)
	if not GameModes.IsTeams(data.mode) then
		return name
	end
	return if type(data.team) == "number" and data.team > 0 then `{name} · Team {data.team}` else name
end

local function paintPlayAgain()
	local button = playAgain
	if not button then
		return
	end
	local text = if queued then ResultsConfig.PlayAgain.Queued else ResultsConfig.PlayAgain.Label
	UiTheme.SetButton(button, string.format(text, queueSize), if queued then Colors.Neutral else Colors.Good, not queued)
end

local function paintTimer()
	local label = timerLabel
	if not label then
		return
	end
	local left = if endingTimer then math.ceil(TimerKit.Remaining(endingTimer)) else 0
	label.Text = if left > 0 then string.format(ResultsConfig.Timer.Text, left) else ResultsConfig.Timer.Done
end

local function paintAwards()
	local quips = Loader.QuipController
	local awards = if quips then quips:GetAwards() else {}
	for index, row in awardRows do
		local award = awards[index]
		row.title.Size = UDim2.new(if award then 0.55 else 1, 0, 0, AWARD_ROW_HEIGHT)
		if award then
			row.title.Text = `{award.icon} {award.title}`
			row.winner.Text = `{award.name} · {award.detail}`
		else
			row.title.Text = if index == 1 then QuipConfig.Awards.Empty else ""
			row.winner.Text = ""
		end
	end
end

local function show(data: { [string]: any })
	local frame = root
	if not frame then
		return
	end
	local key = resultKey(data)
	local result = ResultsConfig.Results[key]
	if titleLabel and result then
		titleLabel.Text = result.title
		titleLabel.TextColor3 = TITLE_COLORS[key] or Colors.Text
	end
	if quoteLabel and result then
		quoteLabel.Text = result.quote
	end
	resultMode = GameModes.Parse(data.mode) or RoundConfig.DefaultMode
	if modeLabel then
		modeLabel.Text = modeText(data)
	end
	local firstShow = not frame.Visible
	for index, stat in STATS do
		local label = statValues[stat.key]
		local value = data[stat.key]
		local amount = if type(value) == "number" then math.floor(value + 0.5) else 0
		if label and firstShow then
			UiMotion.CountUp(label, amount, POP_SECONDS + (index - 1) * STAT_STAGGER)
		elseif label then
			label.Text = Format.Comma(amount)
		end
	end
	wantsQueue = false
	paintAwards()
	paintTimer()
	paintPlayAgain()

	if not frame.Visible then
		frame.Visible = true
		local sound = RESULT_SOUNDS[key]
		if sound then
			Sfx.Play(sound)
		end
		if pop then
			pop.Scale = 0.8
			UiTheme.Tween(pop, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		end
		RequestQueue:Fire({})
	end
end

local function hideSplashes()
	splashToken += 1
	for _, splash in splashes do
		splash.root.Visible = false
	end
end

local function hide()
	hideSplashes()
	if root then
		root.Visible = false
	end
end

local function childAt(parent: Instance, names: { string }): Instance?
	local node: Instance? = parent
	for _, name in names do
		node = node and node:FindFirstChild(name)
	end
	return node
end

local function bindSplash(key: string, spec: { gui: string, root: string, level: { string } })
	local gui = ClientReady.WaitForGui(spec.gui)
	local frame = gui and gui:FindFirstChild(spec.root)
	if not frame or not frame:IsA("GuiObject") then
		warn(`[ResultsController] {spec.gui}/{spec.root} is missing`)
		return
	end
	frame.Visible = false
	local level = childAt(frame, spec.level)
	local bar = childAt(frame, { "Background", XP_BAR, "BarMoving" })
	local xpText = bar and bar:FindFirstChild("xp_text")
	splashes[key] = {
		root = frame,
		pop = UiTheme.New("UIScale", { Name = "Pop" }, frame),
		level = if level and level:IsA("TextLabel") then level else nil,
		mask = bar and bar:FindFirstChildOfClass("UIGradient"),
		xpText = if xpText and xpText:IsA("TextLabel") then xpText else nil,
	}
end

local function fillTo(mask: UIGradient, fraction: number, seconds: number): Tween
	return UiTheme.Tween(mask, seconds, { Offset = Vector2.new(math.clamp(fraction, 0, 1) - MASK_EDGE, 0) })
end

local function playXp(splash: Splash, data: { [string]: any }, token: number)
	local total = if type(data.totalXp) == "number" then data.totalXp else 0
	local gained = if type(data.accountXp) == "number" then data.accountXp else 0
	local beforeLevel, beforeIn, beforeNeed = PlayerLevel.FromXp(total - gained)
	local afterLevel, afterIn, afterNeed = PlayerLevel.FromXp(total)
	local level, mask = splash.level, splash.mask
	if level then
		level.Text = tostring(beforeLevel)
	end
	if splash.xpText then
		splash.xpText.Text = `+{Format.Comma(gained)} XP`
	end
	if not mask then
		return
	end
	local seconds = ResultsConfig.Splash.FillSeconds
	mask.Offset = Vector2.new(beforeIn / math.max(1, beforeNeed) - MASK_EDGE, 0)
	if afterLevel == beforeLevel then
		fillTo(mask, afterIn / math.max(1, afterNeed), seconds)
		return
	end
	fillTo(mask, 1, seconds / 2).Completed:Once(function()
		if splashToken ~= token then
			return
		end
		if level then
			level.Text = tostring(afterLevel)
		end
		mask.Offset = Vector2.new(-MASK_EDGE, 0)
		fillTo(mask, afterIn / math.max(1, afterNeed), seconds / 2)
	end)
end

local function showSplash(key: string, data: { [string]: any }): boolean
	local splash = splashes[key]
	if not splash then
		return false
	end
	hideSplashes()
	local token = splashToken
	splash.root.Visible = true
	splash.pop.Scale = 0.6
	UiTheme.Tween(splash.pop, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	playXp(splash, data, token)
	task.delay(ResultsConfig.Splash.Seconds, function()
		if splashToken ~= token then
			return
		end
		splash.root.Visible = false
		show(data)
	end)
	return true
end

local function buildStat(parent: Frame, stat: { key: string, label: string, icon: string }, index: number)
	local column = (index - 1) % 2
	local rowIndex = math.floor((index - 1) / 2)
	local chip = UiTheme.Frame(
		parent,
		UDim2.new(0.5, -5, 0, 54),
		UDim2.new(column * 0.5, column * 5, 0, rowIndex * 62),
		Colors.Ink,
		stat.key
	)
	chip.BackgroundTransparency = 0.3
	UiTheme.Corner(chip)
	UiTheme.Label(chip, {
		text = stat.icon,
		size = UDim2.fromOffset(40, 54),
		textSize = 24,
	})
	UiTheme.Label(chip, {
		text = stat.label,
		size = UDim2.new(1, -50, 0, 20),
		position = UDim2.fromOffset(44, 6),
		textSize = 12,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	statValues[stat.key] = UiTheme.Label(chip, {
		name = "Value",
		text = "0",
		size = UDim2.new(1, -50, 0, 26),
		position = UDim2.fromOffset(44, 24),
		textSize = 20,
		align = Enum.TextXAlignment.Left,
	})
end

local function build()
	local gui = janitor:Add(UiTheme.Screen("ResultsUi", 50, true), "Destroy") :: ScreenGui
	local backdrop = UiTheme.Frame(gui, UDim2.fromScale(1, 1), nil, Color3.new(0, 0, 0), "Root")
	backdrop.BackgroundTransparency = 0.4
	backdrop.Active = true
	backdrop.Visible = false
	root = backdrop

	local holder = UiTheme.Frame(
		backdrop,
		UDim2.fromOffset(440, 420 + AWARDS_SHIFT),
		UDim2.fromScale(0.5, 0.5),
		nil,
		"Holder"
	)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.BackgroundTransparency = 1
	UiTheme.BindScale(holder)
	local card = UiTheme.Card(holder, UDim2.fromScale(1, 1), UDim2.fromScale(0.5, 0.5), "Card")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	pop = UiTheme.New("UIScale", { Name = "Pop" }, card)

	titleLabel = UiTheme.Label(card, {
		name = "Title",
		size = UDim2.new(1, -20, 0, 62),
		position = UDim2.fromOffset(10, 14),
		textSize = 46,
		font = UiTheme.TitleFont,
	})
	quoteLabel = UiTheme.Label(card, {
		name = "Quote",
		size = UDim2.new(1, -40, 0, 40),
		position = UDim2.fromOffset(20, 76),
		textSize = 15,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
		wrap = true,
	})
	modeLabel = UiTheme.Label(card, {
		name = "Mode",
		size = UDim2.new(1, -40, 0, 22),
		position = UDim2.fromOffset(20, 118),
		textSize = 14,
		color = Colors.Accent,
	})

	local grid = UiTheme.Frame(card, UDim2.new(1, -40, 0, 116), UDim2.fromOffset(20, 148), nil, "Stats")
	grid.BackgroundTransparency = 1
	for index, stat in STATS do
		buildStat(grid, stat, index)
	end

	local awardsFrame =
		UiTheme.Frame(card, UDim2.new(1, -40, 0, AWARDS_HEIGHT), UDim2.fromOffset(20, 272), nil, "Awards")
	awardsFrame.BackgroundTransparency = 1
	for index = 1, QuipConfig.Awards.Max do
		local top = (index - 1) * AWARD_ROW_HEIGHT
		table.insert(awardRows, {
			title = UiTheme.Label(awardsFrame, {
				name = `Award{index}`,
				size = UDim2.new(0.55, 0, 0, AWARD_ROW_HEIGHT),
				position = UDim2.fromOffset(0, top),
				textSize = 14,
				color = Colors.Accent,
				align = Enum.TextXAlignment.Left,
			}),
			winner = UiTheme.Label(awardsFrame, {
				name = `Winner{index}`,
				size = UDim2.new(0.45, 0, 0, AWARD_ROW_HEIGHT),
				position = UDim2.new(0.55, 0, 0, top),
				textSize = 13,
				font = UiTheme.BodyFont,
				color = Colors.Muted,
				align = Enum.TextXAlignment.Right,
			}),
		})
	end

	playAgain = UiTheme.Button(card, {
		name = "PlayAgain",
		text = "",
		color = Colors.Good,
		size = UDim2.new(1, -40, 0, 52),
		position = UDim2.fromOffset(20, 282 + AWARDS_SHIFT),
		textSize = 16,
		onClick = function()
			if queued then
				return
			end
			wantsQueue = true
			JoinQueue:Fire({ mode = resultMode })
		end,
	})
	timerLabel = UiTheme.Label(card, {
		name = "Timer",
		size = UDim2.new(1, -40, 0, 24),
		position = UDim2.fromOffset(20, 346 + AWARDS_SHIFT),
		textSize = 15,
		color = Colors.Muted,
	})
	paintPlayAgain()
end

function ResultsController:IsOpen(): boolean
	return root ~= nil and root.Visible
end

function ResultsController:Init() end

function ResultsController:Start()
	build()
	for key, spec in SPLASHES do
		bindSplash(key, spec)
	end

	janitor:Add(RoundResult.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and not showSplash(resultKey(data), data) then
			show(data)
		end
	end), "Disconnect")

	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		if data.phase == "Ending" then
			if type(data.startedAt) == "number" and type(data.duration) == "number" then
				endingTimer = { startedAt = data.startedAt, duration = data.duration }
			end
			paintTimer()
			return
		end
		endingTimer = nil
		hide()
	end), "Disconnect")

	janitor:Add(QueueState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		queueSize = if type(data.size) == "number" then data.size else 0
		queued = data.inQueue == true
		if queued then
			wantsQueue = false
		elseif wantsQueue and data.open == true then
			JoinQueue:Fire({ mode = resultMode })
		end
		paintPlayAgain()
	end), "Disconnect")

	local nextTick = 0
	janitor:Add(RunService.Heartbeat:Connect(function()
		if not self:IsOpen() then
			return
		end
		local now = os.clock()
		if now < nextTick then
			return
		end
		nextTick = now + REPAINT_SECONDS
		paintTimer()
	end))
end

return ResultsController
