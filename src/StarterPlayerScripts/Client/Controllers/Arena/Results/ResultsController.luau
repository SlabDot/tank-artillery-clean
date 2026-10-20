--!strict
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ResultsConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ResultsConfig")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local TransitionConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/TransitionConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local HudFx = require("../Hud/HudFx")
local HudWidgets = require("../Hud/HudWidgets")
local ResultSplash = require("../View/ResultSplash")
local VictoryBanner = require("../View/VictoryBanner")
local VictoryStage = require("../View/VictoryStage")
local AvatarPortrait = require("../View/AvatarPortrait")
local XpPop = require("../../Core/Ui/XpPop")
local UiMotion = require("../../Core/Ui/UiMotion")
local MapVote = require("./MapVote")
local PlayerChips = require("./PlayerChips")

local RoundResult = Packet("RoundResult")
local RoundState = Packet("RoundState")
local JoinQueue = Packet("JoinQueue")
local LeaveMatch = Packet("LeaveMatch")
local MatchStats = Packet("MatchStats")
local RequestMatchStats = Packet("RequestMatchStats")
local RematchState = Packet("RematchState")
local RematchSeen = Packet("RematchSeen")
local TutorialStep = Packet("TutorialStep")

local RESULTS_GUI = "MatchResults"
local RESULTS_ROOT = "Results"
local VOTE_GUI = "MatchVote"
local ROW_TEMPLATE = "player_row"
-- Ribbon and team-row art are attributes on the authored banner and row, so swapping art stays a Studio edit.
local WON_IMAGE = "WonImage"
local LOST_IMAGE = "LostImage"
local ENEMY_IMAGE = "EnemyImage"
local REWARDS = {
	{ key = "currency", tile = "reward_medals", boost = "medalBoost" },
	{ key = "xp", tile = "reward_tank_xp" },
	{ key = "accountXp", tile = "reward_player_xp", boost = "xpBoost" },
} :: { { key: string, tile: string, boost: string? } }
local RESULT_SOUNDS: { [string]: string } = {
	Won = "Match_Win",
	Lost = "Match_Lose",
}
local QUEUED_TINT = Color3.fromRGB(150, 150, 150)
local POP_SECONDS = 0.35
local COUNT_SECONDS = 0.9
local BANNER_DROP = 0.25
local BANNER_SECONDS = 0.5
local PANEL_DELAY = 0.15
local PANEL_RISE = 0.45
local PANEL_SECONDS = 0.6
local PANEL_TILT = -7
-- The result badge slams onto the header once the panel has landed.
local TITLE_DELAY = 0.6
local TITLE_SLAM = 2.6
local TITLE_SPIN = -24
local TITLE_SECONDS = 0.35
local AMOUNT_PUNCH = 1.25
-- The VICTORY!/DEFEAT ribbon holds this long, then lifts away and the panel grows into its room (the panel's
-- authored RaisedPosition / RaisedSize attributes).
local BANNER_HOLD = 1.8
local BANNER_LIFT = UDim2.fromScale(0, -0.35)
local RAISE_SECONDS = 0.5
local REWARD_DELAY = 0.4
local REWARD_STAGGER = 0.12
local ROW_DELAY = 0.55
local ROW_STAGGER = 0.08
local BUTTON_DELAY = 0.8
local PULSE_TILT = 3
local PULSE_SECONDS = 0.7
local CHOICE_STAGGER = 0.1
local TIMER_TICK_SECONDS = 0.25
local LEADER_WIGGLE = 6
local NOTICE_POP = 0.6
-- A rematch passes through a lobby state on its way to the next round; the doors stay shut over it.
local REMATCH_HOLD_SECONDS = 6
local BOOST_SLAM = 2.6
local BOOST_SECONDS = 0.4
local BOOST_TILT_FROM = -18
local BOOST_TILT = 8
local BOOST_PUNCH = 1.3
local BOOST_FLASH = Color3.fromRGB(120, 255, 120)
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
local SPLASHES: { [string]: { gui: string, root: string, level: { string } } } = {
	Won = { gui = "MatchRoundWon", root = "Round_Won", level = { "Background", "level_icon", "Number_label" } },
}

type Splash = {
	motion: ResultSplash.Splash,
	level: TextLabel?,
	mask: UIGradient?,
	xpText: TextLabel?,
	bar: GuiObject?,
	banner: VictoryBanner.Banner?,
}
type Screen = {
	root: GuiObject,
	shade: GuiObject?,
	shadeRest: number,
	banner: ImageLabel?,
	bannerText: TextLabel?,
	bannerHome: UDim2,
	titles: { TextLabel },
	titleTilt: number,
	panel: GuiObject?,
	panelHome: UDim2,
	panelSize: UDim2,
	rewards: { [string]: { tile: GuiObject, amount: TextLabel?, boost: TextLabel? } },
	standings: Instance?,
	template: ImageLabel?,
	footer: TextLabel?,
	choice: GuiObject?,
	buttons: GuiObject?,
	play: ImageButton?,
	playText: { TextLabel },
	lobby: ImageButton?,
	-- LOBBY's authored size, and PLAY AGAIN's, which LOBBY takes when it is the only button.
	lobbySize: UDim2,
	playSize: UDim2,
	choiceTitle: { TextLabel },
	strip: PlayerChips.Strip?,
	timerBar: GuiObject?,
	timerText: { TextLabel },
	timerFill: GuiObject?,
	notice: { TextLabel },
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

local log = Log.new("ResultsController")

local janitor = Janitor.new()
local screen: Screen? = nil
local splashes: { [string]: Splash } = {}
local splashToken = 0
local rows: { ImageLabel } = {}
local stats: { StatRow } = {}
local lastResult: { [string]: any }? = nil
-- The first match and its rematch end in the lobby, where the guide picks up, so they offer no Play Again.
local tutorialRound = false
-- A Daily Challenge or campaign stage: a lost one offers RETRY, which replays it.
local stageRound = false
-- Set once LOBBY or PLAY AGAIN is pressed: the doors close and this result screen is done.
local leaving = false
local choiceToken = 0
local pulse: Tween? = nil
local defeatGrade: ColorCorrectionEffect? = nil
-- The match's play-again session (RematchState), kept from before the card opens so a late card catches up.
local rematch: { [string]: any }? = nil
local resultMatchId: number? = nil
-- PLAY AGAIN pressed here: shown at once, until the server's next state says how it stands.
local pressed = false
local timerTicks = 0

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

-- A label and its `<name>_shadow` copy, written together.
local function textsAt(parent: Instance?, name: string): { TextLabel }
	local list: { TextLabel } = {}
	for _, path in { name, `{name}_shadow` } do
		local label = textAt(parent, path)
		if label then
			table.insert(list, label)
		end
	end
	return list
end

local function setTexts(labels: { TextLabel }, text: string)
	for _, label in labels do
		label.Text = text
	end
end

-- The live match's label ("1v3" for an uneven team match), kept from RoundState for the results footer.
local matchLabel: string? = nil

local function footerText(data: { [string]: any }): string
	local name = string.upper(matchLabel or GameModes.Name(data.mode))
	local quips = Loader.QuipController
	local award = if quips then quips:GetAwards()[1] else nil
	return if award then `{name}  ·  {string.upper(award.title)}: {award.name}` else name
end

-- PLAY AGAIN wiggles to invite the press. A turn, not a grow: the footer's list layout reads a UIScale as size and
-- would push LOBBY back and forth with it.
local function setPulse(button: GuiObject, on: boolean)
	if (pulse ~= nil) == on then
		return
	end
	if pulse then
		pulse:Cancel()
		pulse = nil
	end
	button.Rotation = 0
	if on then
		button.Rotation = -PULSE_TILT
		local info = TweenInfo.new(PULSE_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
		local created = TweenService:Create(button, info, { Rotation = PULSE_TILT })
		created:Play()
		pulse = created
	end
end

local function mine(): string?
	local state = rematch
	return if pressed then "Again" elseif state then state.mine else nil
end

local function canPress(): boolean
	local state = rematch
	return not pressed and not leaving and (state == nil or state.canChoose == true)
end

-- PLAY AGAIN 2/4 while choosing (just PLAY AGAIN when you are the only one), READY! 2/4 once in, LEADER DECIDES for a
-- party member whose leader has not chosen, RETRY on a lost stage.
local function playLabel(): string
	local labels = ResultsConfig.PlayAgain
	local state = rematch
	local again = if state then tonumber(state.again) or 0 else 0
	local total = if state then tonumber(state.total) or 0 else 0
	if pressed and state and state.mine ~= "Again" then
		again += 1
	end
	local counted = total > 1
	if mine() == "Again" then
		return if counted then string.format(labels.AgainCount, again, total) else labels.Again
	elseif state and state.waitingFor then
		return labels.Leader
	elseif stageRound and lastResult ~= nil and resultKey(lastResult) == "Lost" then
		return labels.Retry
	end
	return if counted then string.format(labels.Count, again, total) else labels.Label
end

local function paintPlayAgain()
	local current = screen
	if not current or not current.play then
		return
	end
	current.play.Visible = not tutorialRound
	if current.lobby then
		current.lobby.Size = if tutorialRound then current.playSize else current.lobbySize
	end
	-- The first match has no rematch to fill this card; it shows the level-up reward waiting in the lobby instead.
	local waiting = current.root:FindFirstChild("tutorial_next", true)
	if waiting and waiting:IsA("GuiObject") and waiting.Visible ~= tutorialRound then
		waiting.Visible = tutorialRound
		if tutorialRound then
			UiMotion.Pop(waiting, 1.15)
		end
	end
	local labels = ResultsConfig.PlayAgain
	setTexts(current.choiceTitle, if tutorialRound then labels.DoneTitle else labels.Title)
	local open = canPress()
	current.play.ImageColor3 = if open then Color3.new(1, 1, 1) else QUEUED_TINT
	setPulse(current.play, open and current.root.Visible)
	setTexts(current.playText, playLabel())
end

-- The bar over the buttons while players choose: WAITING FOR PLAYERS until everyone's buttons have shown, then the
-- seconds left, draining.
local function paintTimer()
	local current = screen
	local bar = current and current.timerBar
	if not current or not bar then
		return
	end
	local state = rematch
	local shown = state ~= nil and state.stage == "Choose" and (tonumber(state.total) or 0) > 1 and not leaving
	bar.Visible = shown
	if not shown or not state then
		return
	end
	local labels = ResultsConfig.PlayAgain
	local endsAt = tonumber(state.endsAt)
	local duration = math.max(1, tonumber(state.duration) or 1)
	local left = if endsAt then math.max(0, endsAt - Workspace:GetServerTimeNow()) else duration
	local text = if not endsAt
		then labels.Waiting
		elseif mine() == "Again" then string.format(labels.Chosen, math.ceil(left))
		else string.format(labels.Choose, math.ceil(left))
	setTexts(current.timerText, text)
	if current.timerFill then
		current.timerFill.Size = UDim2.fromScale(math.clamp(left / duration, 0, 1), 1)
	end
end

local function runTimer()
	timerTicks += 1
	local token = timerTicks
	task.spawn(function()
		while token == timerTicks and screen and screen.root.Visible do
			paintTimer()
			task.wait(TIMER_TICK_SECONDS)
		end
	end)
end

local function chipRows(state: { [string]: any }): { PlayerChips.Row }
	local rows: { PlayerChips.Row } = {}
	local me = Players.LocalPlayer.UserId
	for _, player in if type(state.players) == "table" then state.players else {} do
		if type(player) ~= "table" or type(player.userId) ~= "number" then
			continue
		end
		local choice = if pressed and player.userId == me then "Again" else player.choice
		table.insert(rows, {
			userId = player.userId,
			name = tostring(player.name or "?"),
			status = if choice == "Again" then "In" elseif choice == "Lobby" or choice == "Gone" then "Out" else "Deciding",
			leader = if type(player.leader) == "number" then player.leader else nil,
		})
	end
	return rows
end

-- Everything on the choice: who is in, the buttons and the bar. Only once the choice is showing.
local function paintChoice(animate: boolean)
	local current = screen
	if not current or not current.choice or not current.choice.Visible then
		return
	end
	paintPlayAgain()
	paintTimer()
	local strip = current.strip
	local state = rematch
	if not strip then
		return
	end
	local rows = if state then chipRows(state) else {}
	strip.frame.Visible = #rows > 1
	PlayerChips.Paint(strip, rows, if state then tonumber(state.bots) or 0 else 0, animate)
end

local function showNotice(text: string)
	local current = screen
	if not current then
		return
	end
	if current.buttons then
		current.buttons.Visible = false
	end
	if current.timerBar then
		current.timerBar.Visible = false
	end
	setTexts(current.notice, text)
	for _, label in current.notice do
		label.Visible = true
		HudFx.Pop(label, NOTICE_POP)
	end
end

-- It is settled what happens to this player: the doors shut on GET READY!, BACK TO THE LOBBY or NOBODY ELSE STAYED.
-- A rematch keeps them shut through the switch, until the new arena opens them.
local function goNext(state: { [string]: any })
	if leaving then
		return
	end
	leaving = true
	timerTicks += 1
	local labels = ResultsConfig.PlayAgain
	local doors = Loader.TransitionController
	if state.go == "Rematch" then
		if doors then
			doors:HoldShut(REMATCH_HOLD_SECONDS)
		end
		showNotice(labels.Starting)
	else
		showNotice(if state.go == "Queue" then labels.Alone else labels.Home)
	end
	paintPlayAgain()
	if doors then
		doors:Cover()
	end
end

-- The result card shows on its own for RoundConfig.Phases.Ending, then the choice comes up: who is in, the bar, LOBBY
-- and PLAY AGAIN. The server counts this player's time to choose from here (RematchSeen).
local function revealChoice(current: Screen)
	choiceToken += 1
	local token = choiceToken
	local choice = current.choice
	if not choice then
		return
	end
	choice.Visible = false
	task.delay(RoundConfig.Phases.Ending, function()
		if token ~= choiceToken or not current.root.Visible then
			return
		end
		choice.Visible = true
		for _, label in current.notice do
			label.Visible = false
		end
		if current.buttons then
			current.buttons.Visible = true
		end
		RematchSeen:Fire({ matchId = resultMatchId })
		paintChoice(true)
		runTimer()
		for index, button in { current.lobby, current.play } do
			if button and button.Visible then
				HudFx.Pop(button, 0, index * CHOICE_STAGGER)
				task.delay(index * CHOICE_STAGGER, Sfx.Play, "UI_Pop")
			end
		end
		local state = rematch
		if state and state.stage == "Go" then
			goNext(state)
		end
	end)
end

-- The doors shut first, so the arena never vanishes under the result card.
local function leaveBehindDoors(send: () -> ())
	if leaving then
		return
	end
	leaving = true
	local doors = Loader.TransitionController
	if not doors then
		send()
		return
	end
	doors:Cover(function()
		send()
		-- Refused, or too slow to land before the doors give up: the card is still here, so its buttons work again.
		doors:WhenOpening(function()
			local current = screen
			if current and current.root.Visible then
				leaving = false
				pressed = false
				paintChoice(false)
			end
		end)
	end)
end

local function countUp(label: TextLabel, target: number, delay: number, from: number?)
	local value = Instance.new("NumberValue")
	value.Value = from or 0
	label.Text = `+{Format.Comma(from or 0)}`
	value.Changed:Connect(function(current: number)
		label.Text = `+{Format.Comma(math.floor(current + 0.5))}`
	end)
	task.delay(delay, function()
		local info = TweenInfo.new(COUNT_SECONDS, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		local count = TweenService:Create(value, info, { Value = target })
		count.Completed:Once(function()
			label.Text = `+{Format.Comma(target)}`
			value:Destroy()
			if target > 0 then
				HudFx.Punch(label, AMOUNT_PUNCH)
			end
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
		local ownStroke = row:FindFirstChild("own_stroke")
		if ownStroke and ownStroke:IsA("UIStroke") then
			ownStroke.Enabled = stat.userId == ownId
		end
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
	-- The banner lifts away after a moment, so the panel's own header keeps saying how the match went.
	if result then
		for _, title in current.titles do
			title.Text = result.title
		end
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
	local banner = current.banner
	if banner then
		banner.Visible = true
		banner.Position = current.bannerHome - UDim2.fromScale(0, BANNER_DROP)
		UiTheme.Tween(banner, BANNER_SECONDS, { Position = current.bannerHome }, Enum.EasingStyle.Back)
	end
	local panel = current.panel
	if panel then
		panel.Size = current.panelSize
		panel.Position = current.panelHome + UDim2.fromScale(0, PANEL_RISE)
		local raisedPosition, raisedSize = panel:GetAttribute("RaisedPosition"), panel:GetAttribute("RaisedSize")
		local token = choiceToken
		task.delay(BANNER_HOLD, function()
			if token ~= choiceToken or not current.root.Visible then
				return
			end
			if banner then
				local lift = TweenInfo.new(RAISE_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.In)
				TweenService:Create(banner, lift, { Position = current.bannerHome + BANNER_LIFT }):Play()
			end
			if typeof(raisedPosition) == "UDim2" and typeof(raisedSize) == "UDim2" then
				UiTheme.Tween(panel, RAISE_SECONDS, { Position = raisedPosition, Size = raisedSize }, Enum.EasingStyle.Quart)
			end
		end)
		panel.Rotation = PANEL_TILT
		HudFx.Pop(panel, 0.7, PANEL_DELAY)
		task.delay(PANEL_DELAY, function()
			UiTheme.Tween(panel, PANEL_SECONDS, { Position = current.panelHome, Rotation = 0 }, Enum.EasingStyle.Back)
			Sfx.Play("UI_Pop")
		end)
	end
	local badge = current.titles[1]
	if badge then
		local slam = HudFx.Factor(badge, "Slam")
		slam.Value = 0
		badge.Rotation = current.titleTilt + TITLE_SPIN
		task.delay(TITLE_DELAY, function()
			slam.Value = TITLE_SLAM
			UiTheme.Tween(slam, TITLE_SECONDS, { Value = 1 }, Enum.EasingStyle.Back)
			UiTheme.Tween(badge, TITLE_SECONDS, { Rotation = current.titleTilt }, Enum.EasingStyle.Back)
			Sfx.Play("Reveal_Chime")
		end)
	end
	for index, reward in REWARDS do
		local slot = current.rewards[reward.key]
		if slot then
			HudFx.Pop(slot.tile, 0, REWARD_DELAY + (index - 1) * REWARD_STAGGER)
		end
	end
	if not current.choice and current.play then
		HudFx.Pop(current.play, 0, BUTTON_DELAY)
	end
end

local function boostOf(data: { [string]: any }, key: string?): number
	local multiplier = if key then data[key] else nil
	return if type(multiplier) == "number" and multiplier > 1 then multiplier else 1
end

local function boostText(multiplier: number): string
	local rounded = math.floor(multiplier * 10 + 0.5) / 10
	return `{if rounded % 1 == 0 then string.format("%d", rounded) else tostring(rounded)}X BOOST`
end

-- A boosted reward counts up to what the match paid, then "2X BOOST" slams onto the tile and the amount jumps to
-- the boosted total.
local function slamBoost(tag: TextLabel, amount: TextLabel, base: number, total: number, multiplier: number, delay: number)
	tag.Visible = false
	task.delay(delay, function()
		if not tag.Parent then
			return
		end
		tag.Text = boostText(multiplier)
		tag.Visible = true
		tag.Rotation = BOOST_TILT_FROM
		HudFx.Pop(tag, BOOST_SLAM)
		UiTheme.Tween(tag, BOOST_SECONDS, { Rotation = BOOST_TILT }, Enum.EasingStyle.Back)
		Sfx.Play("Reveal_Chime")
		countUp(amount, total, BOOST_SECONDS * 0.5, base)
		task.delay(BOOST_SECONDS * 0.5 + COUNT_SECONDS, function()
			HudFx.Punch(amount, BOOST_PUNCH)
			HudFx.Flash(amount, BOOST_FLASH)
		end)
	end)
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
		local multiplier = boostOf(data, reward.boost)
		local delay = REWARD_DELAY + POP_SECONDS + (index - 1) * REWARD_STAGGER
		if slot and slot.amount and firstShow and slot.boost and multiplier > 1 then
			local base = math.floor(amount / multiplier + 0.5)
			countUp(slot.amount, base, delay)
			slamBoost(slot.boost, slot.amount, base, amount, multiplier, delay + COUNT_SECONDS)
		elseif slot and slot.amount and firstShow then
			countUp(slot.amount, amount, delay)
		elseif slot and slot.amount then
			slot.amount.Text = `+{Format.Comma(amount)}`
		end
		if slot and slot.boost and not firstShow then
			slot.boost.Visible = multiplier > 1
			slot.boost.Text = boostText(multiplier)
		elseif slot and slot.boost and multiplier <= 1 then
			slot.boost.Visible = false
		end
	end
	paintRows(data, firstShow)
	paintPlayAgain()

	if firstShow then
		current.root.Visible = true
		leaving = false
		revealChoice(current)
		paintPlayAgain()
		if withSound then
			playResultSound(key)
		end
		playEntrance(current)
		RequestMatchStats:Fire({})
		if tutorialRound then
			TutorialStep:Fire({ step = "Results" })
		end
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
	lastResult = nil
	rematch = nil
	pressed = false
	timerTicks += 1
	MapVote.Hide()
	if screen then
		screen.root.Visible = false
		if screen.play then
			setPulse(screen.play, false)
		end
		if screen.strip then
			PlayerChips.Clear(screen.strip)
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
		log:WarnOnce(
			`{spec.gui}/{spec.root}`,
			"%s/%s is missing; the %s splash is not shown",
			spec.gui,
			spec.root,
			key
		)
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
		bar = if bar and bar:IsA("GuiObject") then bar else nil,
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
		if splash.bar then
			XpPop.Play(splash.bar, gained)
		end
		-- A level-up waits for the lobby: the bar fills to the top and the number stays.
		fillTo(mask, if afterLevel == beforeLevel then afterIn / math.max(1, afterNeed) else 1, seconds)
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

-- The victory scene sits between two door transitions; an Ending too short to hold them shows the card at once.
local function stageFits(): boolean
	local doors = TransitionConfig.Seconds * 3 + TransitionConfig.MinShutSeconds + TransitionConfig.LobbyLead
	local ending = RoundConfig.Phases.Ending + RoundConfig.Phases.EndingChoice
	return ending >= ResultsConfig.Stage.CloseDelay + doors + ResultsConfig.Stage.Seconds + RoundConfig.Phases.Ending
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
	if not stageFits() or not VictoryStage.CanShow() then
		return false
	end
	task.delay(ResultsConfig.Stage.CloseDelay, function()
		if splashToken == token then
			playVictory(splash, data, token)
		end
	end)
	return true
end

-- PLAY AGAIN never leaves the card: the server answers with who is in, and the doors shut once it is settled.
local function bindPlay(button: ImageButton)
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		if tutorialRound or leaving then
			return
		end
		local state = rematch
		if state and state.waitingFor then
			HudFx.Wiggle(button, LEADER_WIGGLE)
			return
		end
		if not canPress() then
			return
		end
		pressed = true
		paintChoice(false)
		JoinQueue:Fire({ again = true })
	end)
end

local function bindLobby(button: ImageButton)
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		leaveBehindDoors(function()
			LeaveMatch:Fire({})
		end)
	end)
end

-- The rows are sized by width, which automatic canvas sizing ignores, so the canvas follows the layout. The scrollbar's
-- room is always kept: a bar that came and went with the canvas changed the rows' width, so their height, so the canvas
-- again, in a loop the engine stops with a re-entrancy error.
local function fitCanvas(list: Instance?)
	local layout = list and list:FindFirstChildOfClass("UIListLayout")
	if not list or not list:IsA("ScrollingFrame") or not layout then
		return
	end
	list.VerticalScrollBarInset = Enum.ScrollBarInset.Always
	local padding = list:FindFirstChildOfClass("UIPadding")
	local function fit()
		local edges = if padding then padding.PaddingTop.Offset + padding.PaddingBottom.Offset else 0
		local height = math.ceil(layout.AbsoluteContentSize.Y + edges)
		if list.CanvasSize.Y.Offset ~= height or list.CanvasSize.Y.Scale ~= 0 then
			list.CanvasSize = UDim2.new(0, 0, 0, height)
		end
	end
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
	fit()
end

local function bindScreen(gui: Instance)
	local root = gui:FindFirstChild(RESULTS_ROOT)
	if not root or not root:IsA("GuiObject") then
		log:WarnOnce(
			`{RESULTS_GUI}/{RESULTS_ROOT}`,
			"%s/%s is missing; the results screen is not shown",
			RESULTS_GUI,
			RESULTS_ROOT
		)
		return
	end
	root.Visible = false
	local shade = find(root, "shade")
	local banner = find(root, "banner")
	local panel = find(root, "panel")
	local template = find(panel, `standings/{ROW_TEMPLATE}`)
	local choice = find(root, "choice")
	local play = find(choice, "buttons/play_button")
	local lobby = find(choice, "buttons/lobby_button")
	local players = find(choice, "players")
	local timerBar = find(choice, "timer_bar")
	local rewards = {}
	for _, reward in REWARDS do
		local tile = find(panel, `rewards/{reward.tile}`)
		if tile and tile:IsA("GuiObject") then
			local boost = if reward.boost then textAt(tile, "boost_tag") else nil
			if boost then
				boost.Visible = false
				TextStyle.Apply(boost, "Green")
			end
			rewards[reward.key] = { tile = tile, amount = textAt(tile, "amount"), boost = boost }
		end
	end
	if template then
		template.Visible = false
		fitCanvas(template.Parent)
	end
	fitCanvas(players)
	local titles: { TextLabel } = {}
	local title = textAt(panel, "title")
	if title then
		table.insert(titles, title)
		for _, layer in title:GetChildren() do
			if layer:IsA("TextLabel") then
				table.insert(titles, layer)
			end
		end
	end
	local current: Screen = {
		root = root,
		shade = shade,
		shadeRest = if shade then shade.BackgroundTransparency else 1,
		banner = if banner and banner:IsA("ImageLabel") then banner else nil,
		bannerText = textAt(banner, "banner_text"),
		bannerHome = if banner then banner.Position else UDim2.new(),
		titles = titles,
		titleTilt = if title then title.Rotation else 0,
		panel = panel,
		panelHome = if panel then panel.Position else UDim2.new(),
		panelSize = if panel then panel.Size else UDim2.new(),
		rewards = rewards,
		standings = template and template.Parent,
		template = if template and template:IsA("ImageLabel") then template else nil,
		footer = textAt(panel, "mode_frame/info_text"),
		choice = if choice and choice:IsA("GuiObject") then choice else nil,
		buttons = find(choice, "buttons"),
		play = if play and play:IsA("ImageButton") then play else nil,
		playText = textsAt(play, "play_text"),
		lobby = if lobby and lobby:IsA("ImageButton") then lobby else nil,
		lobbySize = if lobby then lobby.Size else UDim2.new(),
		playSize = if play then play.Size else UDim2.new(),
		choiceTitle = textsAt(find(choice, "header_bar"), "report_text"),
		strip = if players and players:IsA("GuiObject") then PlayerChips.Bind(players) else nil,
		timerBar = if timerBar and timerBar:IsA("GuiObject") then timerBar else nil,
		timerText = textsAt(timerBar, "timer_text"),
		timerFill = find(timerBar, "fill"),
		notice = textsAt(find(root, "notice"), "notice_text"),
	}
	screen = current
	if current.timerBar then
		current.timerBar.Visible = false
	end
	for _, label in current.notice do
		label.Visible = false
	end
	if current.play then
		bindPlay(current.play)
	end
	if current.lobby then
		bindLobby(current.lobby)
	else
		log:WarnOnce(
			"lobby_button",
			"%s/%s/choice/buttons/lobby_button is missing; players cannot leave to the lobby early",
			RESULTS_GUI,
			RESULTS_ROOT
		)
	end
	paintPlayAgain()
end

function ResultsController:IsOpen(): boolean
	return screen ~= nil and screen.root.Visible
end

function ResultsController:Init() end

function ResultsController:Start()
	bindScreen(ClientReady.WaitForGui(RESULTS_GUI))
	MapVote.Bind(ClientReady.WaitForGui(VOTE_GUI))
	for key, spec in SPLASHES do
		bindSplash(key, spec)
	end

	-- The last kill ends the round at once; its K.O. plays out before the doors close on it.
	janitor:Add(RoundResult.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		resultMatchId = if type(data.matchId) == "number" then data.matchId else nil
		rematch = nil
		pressed = false
		local quips = Loader.QuipController
		local wait = if quips then quips:SplashLeft() else 0
		task.delay(wait, function()
			if not showSplash(resultKey(data), data) then
				show(data, true)
			end
		end)
	end), "Disconnect")

	janitor:Add(MatchStats.OnClientEvent:Connect(readStats), "Disconnect")

	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		tutorialRound = data.practice == "First"
		stageRound = data.practice == "Stage"
		if data.phase == "Countdown" or data.phase == "Active" then
			matchLabel = RoundView.ModeLabel(data, Players.LocalPlayer.UserId)
		end
		if data.phase == "Ending" then
			return
		end
		-- Sent to the lobby by someone else's choice (the party leader's LOBBY): the doors close over the switch,
		-- as they do for one's own.
		local doors = Loader.TransitionController
		local current = screen
		local onScreen = (current and current.root.Visible) or MapVote.IsOpen()
		if onScreen and not leaving and doors and doors:IsOpen() then
			doors:Cover()
		end
		hide()
	end), "Disconnect")

	-- Kept even before the card opens, so a card that opens late shows where everyone is at once.
	janitor:Add(RematchState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or data.matchId ~= resultMatchId then
			return
		end
		pressed = false
		rematch = data
		local current = screen
		local choosing = current ~= nil and current.choice ~= nil and current.choice.Visible
		if data.stage == "Vote" and data.mine == "Again" and not leaving then
			timerTicks += 1
			if current then
				current.root.Visible = false
			end
			MapVote.Show(data)
		elseif data.stage == "Go" and (choosing or MapVote.IsOpen()) then
			goNext(data)
		else
			paintChoice(false)
		end
	end), "Disconnect")
end

return ResultsController
