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
local ResultsConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ResultsConfig")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local MatchmakingConfig = require("@game/ReplicatedStorage/Shared/Config/Match/MatchmakingConfig")
local TransitionConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/TransitionConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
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
local MapVote = require("./MapVote")

local RoundResult = Packet("RoundResult")
local RoundState = Packet("RoundState")
local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")
local JoinQueue = Packet("JoinQueue")
local LeaveMatch = Packet("LeaveMatch")
local MatchStats = Packet("MatchStats")
local RequestMatchStats = Packet("RequestMatchStats")
local RematchState = Packet("RematchState")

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
	actions: GuiObject?,
	play: ImageButton?,
	playText: TextLabel?,
	lobby: ImageButton?,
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
-- RematchState on a match server: who is in for the rematch, and when the ready-up ends.
local rematchState: { [string]: any }? = nil
local readyTicks = 0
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

-- A party member's PLAY AGAIN belongs to their leader: in the lobby the queue says who leads; on a match server the
-- roster's `PartyLeader` attribute does, and a member whose leader has already left chooses alone.
local function waitsForLeader(): boolean
	if not ServerRole.IsMatchServer() then
		return not queue.leader
	end
	local me = Players.LocalPlayer
	local leader = me:GetAttribute("PartyLeader")
	return type(leader) == "number" and leader ~= me.UserId and Players:GetPlayerByUserId(leader) ~= nil
end

local function paintPlayAgain()
	local current = screen
	if not current or not current.play then
		return
	end
	current.play.Visible = not tutorialRound
	local labels = ResultsConfig.PlayAgain
	local lost = lastResult ~= nil and resultKey(lastResult) == "Lost"
	local rematch = rematchState
	local leaderOnly = waitsForLeader() and not (rematch and rematch.mine)
	local waiting = queue.queued or queue.again or leaderOnly
	current.play.ImageColor3 = if waiting then QUEUED_TINT else Color3.new(1, 1, 1)
	setPulse(current.play, not waiting and current.root.Visible)
	if current.playText then
		current.playText.Text = if rematch and rematch.mine
			then labels.Again
			elseif queue.queued then string.format(labels.Queued, queue.size)
			elseif queue.again then labels.Again
			elseif leaderOnly then labels.Leader
			elseif stageRound and lost then labels.Retry
			else labels.Label
	end
end

-- The ready-up bar over the buttons once someone on a match server pressed PLAY AGAIN: READY 2/4 and a countdown.
local function paintReady()
	local current = screen
	local bar = current and find(current.actions, "timer_bar")
	if not current or not bar then
		return
	end
	local rematch = rematchState
	local endsAt = if rematch then tonumber(rematch.endsAt) else nil
	bar.Visible = endsAt ~= nil and current.actions ~= nil and current.actions.Visible
	if not endsAt or not rematch then
		return
	end
	local left = math.max(0, endsAt - Workspace:GetServerTimeNow())
	local text = textAt(bar, "timer_text")
	if text then
		local ready, total = tonumber(rematch.ready) or 0, tonumber(rematch.total) or 0
		text.Text = string.format(ResultsConfig.PlayAgain.Rematch, ready, total, math.ceil(left))
	end
	local fill = find(bar, "fill")
	if fill then
		local fraction = math.clamp(left / MatchmakingConfig.Global.RematchWaitSeconds, 0, 1)
		fill.Size = UDim2.fromScale(fraction, 1)
	end
end

local function runReady()
	readyTicks += 1
	local token = readyTicks
	task.spawn(function()
		while token == readyTicks and screen and screen.root.Visible and rematchState do
			paintReady()
			task.wait(0.25)
		end
	end)
end

-- The result card shows on its own for RoundConfig.Phases.Ending, then LOBBY and PLAY AGAIN come up beside the
-- timer; the round waits for the choice (EndingChoice) rather than sending everyone off.
local function revealChoice(current: Screen)
	choiceToken += 1
	local token = choiceToken
	local actions = current.actions
	if not actions then
		return
	end
	actions.Visible = false
	task.delay(RoundConfig.Phases.Ending, function()
		if token ~= choiceToken or not current.root.Visible then
			return
		end
		actions.Visible = true
		paintPlayAgain()
		for index, button in { current.lobby, current.play } do
			if button and button.Visible then
				HudFx.Pop(button, 0, index * CHOICE_STAGGER)
				task.delay(index * CHOICE_STAGGER, Sfx.Play, "UI_Pop")
			end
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
				queue.again = false
				paintPlayAgain()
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
	if not current.actions and current.play then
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
	lastResult = nil
	rematchState = nil
	readyTicks += 1
	queue.again = false
	MapVote.Hide()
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

local function bindPlay(button: ImageButton)
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		-- On a match server PLAY AGAIN is a rematch right here: the card stays up until it starts.
		if ServerRole.IsMatchServer() and not tutorialRound then
			if waitsForLeader() then
				return
			end
			if not queue.again then
				queue.again = true
				paintPlayAgain()
				JoinQueue:Fire({ again = true })
			end
			return
		end
		if queue.queued or queue.again or not queue.leader then
			return
		end
		queue.again = true
		paintPlayAgain()
		leaveBehindDoors(function()
			JoinQueue:Fire({ again = true })
		end)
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
	local lobby = find(actions, "lobby_button")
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
	end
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
		actions = actions,
		play = if play and play:IsA("ImageButton") then play else nil,
		playText = textAt(play, "play_text"),
		lobby = if lobby and lobby:IsA("ImageButton") then lobby else nil,
	}
	screen = current
	local timerBar = find(actions, "timer_bar")
	if timerBar then
		timerBar.Visible = false
	end
	if current.play then
		bindPlay(current.play)
	end
	if current.lobby then
		bindLobby(current.lobby)
	else
		warn(`[ResultsController] {RESULTS_GUI}/{RESULTS_ROOT}/footer/lobby_button is missing: no early LOBBY`)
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
		-- Sent to the lobby by someone else's choice (the party leader's PLAY AGAIN): the doors close over the switch,
		-- as they do for one's own.
		local doors = Loader.TransitionController
		local current = screen
		local onScreen = (current and current.root.Visible) or MapVote.IsOpen()
		if onScreen and not leaving and doors and doors:IsOpen() then
			doors:Cover()
		end
		hide()
	end), "Disconnect")

	-- A leader who leaves frees their members to choose for themselves.
	janitor:Add(Players.PlayerRemoving:Connect(function()
		task.defer(paintPlayAgain)
	end), "Disconnect")

	janitor:Add(RematchState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or not (self:IsOpen() or MapVote.IsOpen()) then
			return
		end
		if data.stage == "Vote" then
			readyTicks += 1
			if screen then
				screen.root.Visible = false
			end
			MapVote.Show(data)
			return
		end
		local starting = rematchState == nil
		rematchState = data
		queue.again = data.mine == true or queue.again
		paintPlayAgain()
		paintReady()
		if starting then
			runReady()
		end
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

end

return ResultsController
