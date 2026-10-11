--!strict
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local ResultsConfig = require(ReplicatedStorage.Shared.Config.ResultsConfig)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local GameModes = require(ReplicatedStorage.Shared.Util.GameModes)
local LevelUnlocks = require(ReplicatedStorage.Shared.Util.LevelUnlocks)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudFolder = script.Parent:WaitForChild("Hud")
local HudFx = require(HudFolder:WaitForChild("HudFx"))
local HudWidgets = require(HudFolder:WaitForChild("HudWidgets"))
local ResultSplash = require(script.Parent:WaitForChild("View"):WaitForChild("ResultSplash"))
local VictoryBanner = require(script.Parent:WaitForChild("View"):WaitForChild("VictoryBanner"))
local VictoryStage = require(script.Parent:WaitForChild("View"):WaitForChild("VictoryStage"))
local AvatarPortrait = require(script.Parent:WaitForChild("View"):WaitForChild("AvatarPortrait"))

local RoundResult = Packet("RoundResult")
local RoundState = Packet("RoundState")
local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")
local JoinQueue = Packet("JoinQueue")
local MatchStats = Packet("MatchStats")
local RequestMatchStats = Packet("RequestMatchStats")

local Colors = UiTheme.Colors

local RESULTS_GUI = "MatchResults"
local RESULTS_ROOT = "Results"
local ROW_TEMPLATE = "player_row"
-- Ribbon and team-row art are attributes on the authored banner and row, so swapping art stays a Studio edit.
local WON_IMAGE = "WonImage"
local LOST_IMAGE = "LostImage"
local ENEMY_IMAGE = "EnemyImage"
local REWARDS = {
	{ key = "currency", tile = "reward_medals" },
	{ key = "xp", tile = "reward_tank_xp" },
	{ key = "accountXp", tile = "reward_player_xp" },
}
local RESULT_SOUNDS: { [string]: string } = {
	Won = "Match_Win",
	Lost = "Match_Lose",
}
local QUEUED_TINT = Color3.fromRGB(150, 150, 150)
local REPAINT_SECONDS = 0.25
local POP_SECONDS = 0.35
local COUNT_SECONDS = 0.9
local BANNER_DROP = 0.25
local BANNER_SECONDS = 0.5
local PANEL_DELAY = 0.15
local PANEL_RISE = 0.08
local PANEL_SECONDS = 0.45
local REWARD_DELAY = 0.4
local REWARD_STAGGER = 0.12
local ROW_DELAY = 0.55
local ROW_STAGGER = 0.08
local BUTTON_DELAY = 0.8
local PULSE_SCALE = 1.05
local PULSE_SECONDS = 0.7
-- A lost round has no splash of its own: the final blast and your tank's death play out while the world drains
-- of colour, then the results card comes in over it.
local DEFEAT_HOLD = 1.8
local DEFEAT_FADE = 1.2
local DEFEAT_SATURATION = -0.75
local DEFEAT_BRIGHTNESS = -0.06
local DEFEAT_TINT = Color3.fromRGB(255, 226, 226)
-- The authored XP bar masks (UIGradient transparency) turn clear here, so Offset = fill - MASK_EDGE.
local MASK_EDGE = 0.496
local XP_BAR = "ProgressBar/barbkg"
-- After the reward tiles count up, the level strip fills; a level gained bumps the badge, then the reveal shows what
-- it unlocked.
local LEVEL_STRIP = "level_strip"
local LEVEL_UP_SOUND = "Reveal_Chime"
local LEVEL_UP_POP = 1.5
local LEVEL_REVEAL_DELAY = 0.8
local SPLASHES: { [string]: { gui: string, root: string, level: { string } } } = {
	Won = { gui = "MatchRoundWon", root = "Round_Won", level = { "Background", "level_icon", "Number_label" } },
}

type Splash = {
	motion: ResultSplash.Splash,
	level: TextLabel?,
	mask: UIGradient?,
	xpText: TextLabel?,
	banner: VictoryBanner.Banner?,
}
type LevelStrip = {
	root: Instance,
	badge: TextLabel?,
	badgeHolder: GuiObject?,
	mask: UIGradient?,
	barText: TextLabel?,
	gain: TextLabel?,
	levelUp: GuiObject?,
	nextIcon: ImageLabel?,
	nextTitle: TextLabel?,
	nextName: TextLabel?,
}
type Screen = {
	root: GuiObject,
	level: LevelStrip?,
	shade: GuiObject?,
	shadeRest: number,
	banner: ImageLabel?,
	bannerText: TextLabel?,
	bannerHome: UDim2,
	panel: GuiObject?,
	panelHome: UDim2,
	rewards: { [string]: { tile: GuiObject, amount: TextLabel? } },
	standings: Instance?,
	template: ImageLabel?,
	footer: TextLabel?,
	actions: GuiObject?,
	timer: TextLabel?,
	timerFill: GuiObject?,
	play: ImageButton?,
	playText: TextLabel?,
}
type StatRow = {
	userId: number,
	name: string,
	team: number,
	damage: number,
	kills: number,
	deaths: number,
	look: any?,
}

local ResultsController = {}

local janitor = Janitor.new()
local screen: Screen? = nil
local splashes: { [string]: Splash } = {}
local splashToken = 0
local levelToken = 0
local rows: { ImageLabel } = {}
local stats: { StatRow } = {}
local lastResult: { [string]: any }? = nil
-- The first match and its rematch end in the lobby, where the guide picks up, so they offer no Play Again.
local tutorialRound = false
local pulse: Tween? = nil
local defeatGrade: ColorCorrectionEffect? = nil

local endingTimer: TimerKit.Timer? = nil
-- The server's queue snapshot for this player: queued, a Play Again waiting for the lobby, and whether this
-- player decides for their party.
local queue = { queued = false, size = 0, again = false, leader = true }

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

local function find(parent: Instance?, path: string): any
	return if parent then HudWidgets.Find(parent, path) else nil
end

local function textAt(parent: Instance?, path: string): TextLabel?
	local found = find(parent, path)
	return if found and found:IsA("TextLabel") then found else nil
end

local function footerText(data: { [string]: any }): string
	local name = string.upper(GameModes.Name(data.mode))
	local quips = Loader.QuipController
	local award = if quips then quips:GetAwards()[1] else nil
	return if award then `{name}  ·  {string.upper(award.title)}: {award.name}` else name
end

local function setPulse(button: GuiObject, on: boolean)
	if (pulse ~= nil) == on then
		return
	end
	local factor = HudFx.Factor(button, "Pulse")
	if pulse then
		pulse:Cancel()
		pulse = nil
	end
	factor.Value = 1
	if on then
		local info = TweenInfo.new(PULSE_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
		local created = TweenService:Create(factor, info, { Value = PULSE_SCALE })
		created:Play()
		pulse = created
	end
end

local function paintPlayAgain()
	local current = screen
	if not current or not current.play then
		return
	end
	current.play.Visible = not tutorialRound
	local labels = ResultsConfig.PlayAgain
	local waiting = queue.queued or queue.again or not queue.leader
	current.play.ImageColor3 = if waiting then QUEUED_TINT else Color3.new(1, 1, 1)
	setPulse(current.play, not waiting and current.root.Visible)
	if current.playText then
		current.playText.Text = if queue.queued
			then string.format(labels.Queued, queue.size)
			elseif queue.again then labels.Again
			elseif not queue.leader then labels.Leader
			else labels.Label
	end
end

local function paintTimer()
	local current = screen
	if not current then
		return
	end
	local timer = endingTimer
	local remaining = if timer then TimerKit.Remaining(timer) else 0
	local left = math.ceil(remaining)
	if current.timer then
		current.timer.Text = if left > 0 then string.format(ResultsConfig.Timer.Text, left) else ResultsConfig.Timer.Done
	end
	local fill = current.timerFill
	if fill then
		local fraction = if timer and timer.duration > 0 then math.clamp(remaining / timer.duration, 0, 1) else 0
		UiTheme.Tween(fill, REPAINT_SECONDS, { Size = UDim2.fromScale(fraction, 1) }, Enum.EasingStyle.Linear)
	end
end

local function countUp(label: TextLabel, target: number, delay: number)
	local value = Instance.new("NumberValue")
	label.Text = "+0"
	value.Changed:Connect(function(current: number)
		label.Text = `+{Format.Comma(math.floor(current + 0.5))}`
	end)
	task.delay(delay, function()
		local info = TweenInfo.new(COUNT_SECONDS, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		local count = TweenService:Create(value, info, { Value = target })
		count.Completed:Once(function()
			label.Text = `+{Format.Comma(target)}`
			value:Destroy()
		end)
		count:Play()
	end)
end

local function amountOf(data: { [string]: any }, key: string): number
	local value = data[key]
	return if type(value) == "number" then math.max(0, math.floor(value + 0.5)) else 0
end

local function isWinner(row: StatRow, data: { [string]: any }): boolean
	if type(data.winnerTeam) == "number" and data.winnerTeam > 0 then
		return row.team == data.winnerTeam
	end
	return row.userId == data.winnerUserId
end

local function sortedStats(data: { [string]: any }): { StatRow }
	local list = table.clone(stats)
	table.sort(list, function(a, b)
		local aWon, bWon = isWinner(a, data), isWinner(b, data)
		if aWon ~= bWon then
			return aWon
		end
		if a.kills ~= b.kills then
			return a.kills > b.kills
		end
		return a.damage > b.damage
	end)
	return list
end

local function clearRows()
	for _, row in rows do
		row:Destroy()
	end
	table.clear(rows)
end

local function paintRows(data: { [string]: any }, animate: boolean)
	local current = screen
	local template = current and current.template
	if not current or not template then
		return
	end
	clearRows()
	local teams = GameModes.IsTeams(data.mode)
	local enemyImage = template:GetAttribute(ENEMY_IMAGE)
	local ownId = Players.LocalPlayer.UserId
	for index, stat in sortedStats(data) do
		local row = template:Clone()
		row.Name = `row_{index}`
		row.LayoutOrder = index
		row.Visible = true
		if teams and stat.team == 2 and type(enemyImage) == "string" then
			row.Image = enemyImage
		end
		local own = stat.userId == ownId
		local fields: { [string]: string } = {
			place_text = `#{index}`,
			player_name = stat.name,
			dmg_text = Format.Comma(stat.damage),
			kills_text = tostring(stat.kills),
			deaths_text = tostring(stat.deaths),
		}
		for name, text in fields do
			local label = textAt(row, name)
			if label then
				label.Text = text
				if own and (name == "place_text" or name == "player_name") then
					label.TextColor3 = Colors.Accent
				end
			end
		end
		local icon = find(row, "player_icon")
		if icon and icon:IsA("ImageLabel") then
			AvatarPortrait.Fill(icon, stat.userId, stat.look)
		end
		row.Parent = template.Parent
		table.insert(rows, row)
		if animate then
			HudFx.Pop(row, 0, ROW_DELAY + (index - 1) * ROW_STAGGER)
		end
	end
end

local function readStats(data: any)
	if type(data) ~= "table" or type(data.rows) ~= "table" then
		return
	end
	local list: { StatRow } = {}
	for _, row in data.rows do
		if type(row) == "table" and type(row.userId) == "number" then
			table.insert(list, {
				userId = row.userId,
				name = if type(row.name) == "string" then row.name else "?",
				team = if type(row.team) == "number" then row.team else 0,
				damage = if type(row.damage) == "number" then math.floor(row.damage) else 0,
				kills = if type(row.kills) == "number" then row.kills else 0,
				deaths = if type(row.deaths) == "number" then row.deaths else 0,
				look = if type(row.look) == "table" then row.look else nil,
			})
		end
	end
	stats = list
	if lastResult and screen and screen.root.Visible then
		paintRows(lastResult, false)
	end
end

local function paintBanner(key: string)
	local current = screen
	if not current then
		return
	end
	local result = ResultsConfig.Results[key]
	if current.bannerText and result then
		current.bannerText.Text = result.title
	end
	local banner = current.banner
	local art = banner and banner:GetAttribute(if key == "Won" then WON_IMAGE else LOST_IMAGE)
	if banner and type(art) == "string" then
		banner.Image = art
	end
end

local function playEntrance(current: Screen)
	if current.shade then
		current.shade.BackgroundTransparency = 1
		UiTheme.Tween(current.shade, POP_SECONDS, { BackgroundTransparency = current.shadeRest })
	end
	if current.banner then
		current.banner.Position = current.bannerHome - UDim2.fromScale(0, BANNER_DROP)
		UiTheme.Tween(current.banner, BANNER_SECONDS, { Position = current.bannerHome }, Enum.EasingStyle.Back)
	end
	local panel = current.panel
	if panel then
		panel.Position = current.panelHome + UDim2.fromScale(0, PANEL_RISE)
		HudFx.Pop(panel, 0.85, PANEL_DELAY)
		task.delay(PANEL_DELAY, function()
			UiTheme.Tween(panel, PANEL_SECONDS, { Position = current.panelHome }, Enum.EasingStyle.Quart)
		end)
	end
	for index, reward in REWARDS do
		local slot = current.rewards[reward.key]
		if slot then
			HudFx.Pop(slot.tile, 0, REWARD_DELAY + (index - 1) * REWARD_STAGGER)
		end
	end
	local actions = current.actions or current.play
	if actions then
		HudFx.Pop(actions, 0, BUTTON_DELAY)
	end
end

local function playResultSound(key: string)
	local sound = RESULT_SOUNDS[key]
	if sound then
		Sfx.Play(sound)
	end
end

local function fillTo(mask: UIGradient, fraction: number, seconds: number): Tween
	return UiTheme.Tween(mask, seconds, { Offset = Vector2.new(math.clamp(fraction, 0, 1) - MASK_EDGE, 0) })
end

local function paintNext(strip: LevelStrip, level: number)
	local nextLevel, unlock = LevelUnlocks.Next(level)
	if strip.nextTitle then
		strip.nextTitle.Text = if nextLevel then `NEXT: LV {nextLevel}` else "MAX LEVEL"
	end
	if strip.nextName then
		strip.nextName.Text = if unlock then string.upper(LevelUnlocks.Name(unlock)) else "ALL UNLOCKED!"
	end
	local icon = strip.nextIcon
	if icon then
		local image = if unlock then LevelUnlocks.Image(unlock) else ""
		local fallback = if unlock then strip.root:GetAttribute(`Icon_{unlock.kind}`) else nil
		icon.Image = if image ~= "" then image elseif type(fallback) == "string" then fallback else ""
	end
end

local function paintLevel(strip: LevelStrip, level: number, inLevel: number, need: number)
	if strip.badge then
		strip.badge.Text = `LEVEL {level}`
	end
	if strip.barText then
		strip.barText.Text = `{Format.Comma(inLevel)} / {Format.Comma(need)} XP`
	end
	paintNext(strip, level)
end

local function celebrateLevel(strip: LevelStrip)
	Sfx.Play(LEVEL_UP_SOUND)
	if strip.badgeHolder then
		HudFx.Pop(strip.badgeHolder, LEVEL_UP_POP, 0)
	end
	local levelUp = strip.levelUp
	if levelUp then
		levelUp.Visible = true
		HudFx.Pop(levelUp, LEVEL_UP_POP, 0)
	end
end

local function revealUnlocks(before: number, after: number, token: number)
	task.delay(LEVEL_REVEAL_DELAY, function()
		local reveal = Loader.RewardRevealController
		if levelToken == token and reveal then
			reveal:ShowLevelUp(after, LevelUnlocks.Between(before, after))
		end
	end)
end

-- Every result, won or lost, fills the level strip from where the match started to where it ended.
local function playLevel(strip: LevelStrip, data: { [string]: any }, delay: number)
	levelToken += 1
	local token = levelToken
	local total = if type(data.totalXp) == "number" then data.totalXp else 0
	local gained = if type(data.accountXp) == "number" then data.accountXp else 0
	local before, beforeIn, beforeNeed = PlayerLevel.FromXp(total - gained)
	local after, afterIn, afterNeed = PlayerLevel.FromXp(total)
	paintLevel(strip, before, beforeIn, beforeNeed)
	if strip.gain then
		strip.gain.Text = `+{Format.Comma(gained)} XP`
	end
	if strip.levelUp then
		strip.levelUp.Visible = false
	end
	local mask = strip.mask
	if not mask then
		return
	end
	local seconds = ResultsConfig.Splash.FillSeconds
	mask.Offset = Vector2.new(beforeIn / math.max(1, beforeNeed) - MASK_EDGE, 0)
	task.delay(delay, function()
		if levelToken ~= token then
			return
		end
		if after == before then
			fillTo(mask, afterIn / math.max(1, afterNeed), seconds)
			return
		end
		fillTo(mask, 1, seconds / 2).Completed:Once(function()
			if levelToken ~= token then
				return
			end
			paintLevel(strip, after, afterIn, afterNeed)
			celebrateLevel(strip)
			mask.Offset = Vector2.new(-MASK_EDGE, 0)
			fillTo(mask, afterIn / math.max(1, afterNeed), seconds / 2)
			revealUnlocks(before, after, token)
		end)
	end)
end

local function show(data: { [string]: any }, withSound: boolean)
	local current = screen
	if not current then
		return
	end
	local key = resultKey(data)
	local firstShow = not current.root.Visible
	lastResult = data
	paintBanner(key)
	if current.footer then
		current.footer.Text = footerText(data)
	end
	for index, reward in REWARDS do
		local slot = current.rewards[reward.key]
		local amount = amountOf(data, reward.key)
		if slot and slot.amount and firstShow then
			countUp(slot.amount, amount, REWARD_DELAY + POP_SECONDS + (index - 1) * REWARD_STAGGER)
		elseif slot and slot.amount then
			slot.amount.Text = `+{Format.Comma(amount)}`
		end
	end
	paintRows(data, firstShow)
	paintTimer()
	paintPlayAgain()
	if firstShow and current.level then
		playLevel(current.level, data, REWARD_DELAY + POP_SECONDS + COUNT_SECONDS)
	end

	if firstShow then
		current.root.Visible = true
		paintPlayAgain()
		if withSound then
			playResultSound(key)
		end
		playEntrance(current)
		RequestQueue:Fire({})
		RequestMatchStats:Fire({})
	end
end

local function hideSplashes()
	splashToken += 1
	VictoryStage.Hide()
	if defeatGrade then
		defeatGrade:Destroy()
		defeatGrade = nil
	end
	for _, splash in splashes do
		ResultSplash.Hide(splash.motion)
		if splash.banner then
			VictoryBanner.Stop(splash.banner)
		end
	end
end

local function hide()
	hideSplashes()
	levelToken += 1
	lastResult = nil
	if screen then
		screen.root.Visible = false
		if screen.play then
			setPulse(screen.play, false)
		end
	end
	clearRows()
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
	local level = childAt(frame, spec.level)
	local track = childAt(frame, { "Background", XP_BAR })
	local bar = track and track:FindFirstChild("BarMoving")
	local xpText = track and track:FindFirstChild("xp_text", true)
	local motion = ResultSplash.Bind(frame, spec.level[2])
	ResultSplash.Hide(motion)
	local background = frame:FindFirstChild("Background")
	splashes[key] = {
		motion = motion,
		level = if level and level:IsA("TextLabel") then level else nil,
		mask = bar and bar:FindFirstChildOfClass("UIGradient"),
		xpText = if xpText and xpText:IsA("TextLabel") then xpText else nil,
		banner = if key == "Won" and background then VictoryBanner.Bind(background) else nil,
	}
end

local function playXp(splash: Splash, data: { [string]: any }, token: number, delay: number)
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
	task.delay(delay, function()
		if splashToken ~= token then
			return
		end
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
			ResultSplash.Bump(splash.motion)
			Sfx.Play("UI_Pop")
			mask.Offset = Vector2.new(-MASK_EDGE, 0)
			fillTo(mask, afterIn / math.max(1, afterNeed), seconds / 2)
		end)
	end)
end

local function playSplash(key: string, splash: Splash, data: { [string]: any }, token: number, seconds: number)
	playResultSound(key)
	local fillDelay = ResultSplash.Play(splash.motion)
	if splash.banner then
		VictoryBanner.Play(splash.banner)
	end
	playXp(splash, data, token, fillDelay)
	task.delay(seconds, function()
		if splashToken ~= token then
			return
		end
		VictoryStage.DropCards()
		if splash.banner then
			VictoryBanner.Stop(splash.banner)
		end
		ResultSplash.Leave(splash.motion)
		show(data, false)
	end)
end

-- The won splash has no backdrop of its own: it plays over the victory scene, which is built behind the
-- transition doors because the rebuilt ground takes a moment to load.
local function playVictory(splash: Splash, data: { [string]: any }, token: number)
	local doors = Loader.TransitionController
	doors:Cover(function()
		if splashToken ~= token then
			return
		end
		if not VictoryStage.Build(splash.motion.root) then
			doors:Uncover()
			show(data, true)
			return
		end
		VictoryStage.WhenReady(function()
			if splashToken ~= token then
				return
			end
			doors:Uncover(function()
				if splashToken == token then
					VictoryStage.Reveal()
					playSplash("Won", splash, data, token, ResultsConfig.Stage.Seconds)
				end
			end)
		end)
	end)
end

local function playDefeat(data: { [string]: any }, token: number)
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "DefeatGrade"
	grade.Parent = Lighting
	defeatGrade = grade
	UiTheme.Tween(grade, DEFEAT_FADE, {
		Saturation = DEFEAT_SATURATION,
		Brightness = DEFEAT_BRIGHTNESS,
		TintColor = DEFEAT_TINT,
	})
	task.delay(DEFEAT_HOLD, function()
		if splashToken == token then
			show(data, true)
		end
	end)
end

local function showSplash(key: string, data: { [string]: any }): boolean
	if key == "Lost" then
		hideSplashes()
		playDefeat(data, splashToken)
		return true
	end
	local splash = splashes[key]
	if not splash then
		return false
	end
	hideSplashes()
	local token = splashToken
	if not VictoryStage.CanShow() then
		return false
	end
	task.delay(ResultsConfig.Stage.CloseDelay, function()
		if splashToken == token then
			playVictory(splash, data, token)
		end
	end)
	return true
end

local function bindPlay(button: ImageButton)
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		if queue.queued or queue.again or not queue.leader then
			return
		end
		queue.again = true
		paintPlayAgain()
		JoinQueue:Fire({ again = true })
	end)
end

local function bindLevelStrip(panel: Instance?): LevelStrip?
	local strip = find(panel, LEVEL_STRIP)
	if not strip then
		return nil
	end
	local badge = find(strip, "level_badge")
	local moving = strip:FindFirstChild("BarMoving", true)
	local levelUp = find(strip, "levelup_text")
	local icon = find(strip, "next_icon")
	if levelUp and levelUp:IsA("GuiObject") then
		levelUp.Visible = false
	end
	return {
		root = strip,
		badge = textAt(badge, "level_text"),
		badgeHolder = if badge and badge:IsA("GuiObject") then badge else nil,
		mask = moving and moving:FindFirstChildOfClass("UIGradient"),
		barText = if moving then textAt(moving, "xp_text") else nil,
		gain = textAt(strip, "gain_text"),
		levelUp = if levelUp and levelUp:IsA("GuiObject") then levelUp else nil,
		nextIcon = if icon and icon:IsA("ImageLabel") then icon else nil,
		nextTitle = textAt(strip, "next_title"),
		nextName = textAt(strip, "next_name"),
	}
end

local function bindScreen(gui: Instance)
	local root = gui:FindFirstChild(RESULTS_ROOT)
	if not root or not root:IsA("GuiObject") then
		warn(`[ResultsController] {RESULTS_GUI}/{RESULTS_ROOT} is missing`)
		return
	end
	root.Visible = false
	local shade = find(root, "shade")
	local banner = find(root, "banner")
	local panel = find(root, "panel")
	local template = find(panel, `standings/{ROW_TEMPLATE}`)
	local actions = find(root, "footer")
	local play = find(actions, "play_button")
	local rewards = {}
	for _, reward in REWARDS do
		local tile = find(panel, `rewards/{reward.tile}`)
		if tile and tile:IsA("GuiObject") then
			rewards[reward.key] = { tile = tile, amount = textAt(tile, "amount") }
		end
	end
	if template then
		template.Visible = false
	end
	local current: Screen = {
		root = root,
		level = bindLevelStrip(panel),
		shade = shade,
		shadeRest = if shade then shade.BackgroundTransparency else 1,
		banner = if banner and banner:IsA("ImageLabel") then banner else nil,
		bannerText = textAt(banner, "banner_text"),
		bannerHome = if banner then banner.Position else UDim2.new(),
		panel = panel,
		panelHome = if panel then panel.Position else UDim2.new(),
		rewards = rewards,
		standings = template and template.Parent,
		template = if template and template:IsA("ImageLabel") then template else nil,
		footer = textAt(panel, "mode_frame/info_text"),
		actions = actions,
		timer = textAt(actions, "timer_bar/timer_text"),
		timerFill = find(actions, "timer_bar/fill"),
		play = if play and play:IsA("ImageButton") then play else nil,
		playText = textAt(play, "play_text"),
	}
	screen = current
	if current.play then
		bindPlay(current.play)
	end
	paintPlayAgain()
end

function ResultsController:IsOpen(): boolean
	return screen ~= nil and screen.root.Visible
end

function ResultsController:Init() end

function ResultsController:Start()
	bindScreen(ClientReady.WaitForGui(RESULTS_GUI))
	for key, spec in SPLASHES do
		bindSplash(key, spec)
	end

	janitor:Add(RoundResult.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and not showSplash(resultKey(data), data) then
			show(data, true)
		end
	end), "Disconnect")

	janitor:Add(MatchStats.OnClientEvent:Connect(readStats), "Disconnect")

	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		tutorialRound = data.practice == "First"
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
		queue.size = if type(data.size) == "number" then data.size else 0
		queue.queued = data.inQueue == true
		queue.again = data.again == true
		queue.leader = data.leader ~= false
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
