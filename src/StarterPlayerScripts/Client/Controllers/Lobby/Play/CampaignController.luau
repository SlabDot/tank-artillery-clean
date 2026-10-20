--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local PullRetry = require("@game/ReplicatedStorage/Shared/Util/Core/PullRetry")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local GuideGate = require("@game/ReplicatedStorage/Shared/Util/Match/GuideGate")
local LobbyPanels = require("../LobbyPanels")
local LobbyPace = require("../LobbyPace")
local UiMotion = require("../../Core/Ui/UiMotion")
local Badge = require("../../Core/Ui/Badge")
local UiFocus = require("../../Core/Ui/UiFocus")
local ArenaContext = require("../../Arena/View/ArenaContext")

local RequestStages = Packet("RequestStages")
local StageState = Packet("StageState")
local PlayStage = Packet("PlayStage")
local StageResult = Packet("StageResult")
local PromptProduct = Packet("PromptProduct")

-- The CAMPAIGN and DAILY pages are tabs of the Play menu; only the stars popup has a gui of its own.
local MODES_GUI = "QueueGameModes"
local MODES_PANEL = "GameModes"
local RESULT_GUI = "LobbyCampaign"
local LIT = Color3.new(1, 1, 1)
local UNLIT = Color3.fromRGB(40, 44, 60)
local GOAL_UNLIT = Color3.fromRGB(70, 74, 92)
local NODE_OPEN = Color3.fromRGB(255, 196, 60)
local NODE_LOCKED = Color3.fromRGB(110, 116, 132)
local GREEN = Color3.fromRGB(29, 255, 93)
local BLUE = Color3.fromRGB(60, 170, 255)
local STAR_POP = 1.35
local PLAY_X = 0.36
local PLAY_NARROW = 0.58
local PLAY_WIDE = 0.8
local STAR_GAP = 0.35
-- The stars popup waits for the lobby, like the level road's prompt: after the results, out of the arena.
local RESULT_MOMENT = "CampaignResult"
local RESULT_GIVE_UP_SECONDS = 90
local RESULT_FOCUS = "StageResult"
local IN_MATCH_ATTRIBUTE = "InMatch"

type State = {
	stars: { [string]: number },
	chests: { [string]: boolean },
	unlocked: { [string]: boolean },
	day: number,
	picks: { string },
	dailyCleared: { [string]: boolean },
	dailyChest: boolean,
}

-- The Campaign and Daily Challenges panel (StageService decides everything; this only shows it and asks to play).
local CampaignController = {}

local log = Log.new("CampaignController")

local janitor = Janitor.new()
local root: Instance? = nil
local resultRoot: GuiObject? = nil
local state: State? = nil
local selected: string? = nil
local nodes: { [string]: GuiObject } = {}
local dailyCards: { GuiObject } = {}
local nextStage: string? = nil
local resultToken = 0
local resultShade: GuiObject? = nil
-- The daily challenge the result's SKIP would buy.
local skipFor: string? = nil
-- The open result is a daily challenge's: closing it goes back to the Daily Challenges.
local resultDaily = false

local function find(parent: Instance?, name: string): any
	return if parent then parent:FindFirstChild(name, true) else nil
end

local function setText(parent: Instance?, name: string, value: string)
	local label = find(parent, name)
	if label and label:IsA("TextLabel") then
		label.Text = value
	end
end

local function chapterOf(stageId: string): StageConfig.Chapter?
	return (StageConfig.ChapterOf(stageId))
end

local function starsOf(stageId: string): number
	return if state then state.stars[stageId] or 0 else 0
end

-- A daily stage is open when it is one of today's picks; a campaign stage when the server says so.
local function unlocked(stageId: string): boolean
	if not state then
		return false
	end
	if StageConfig.IsDaily(stageId) then
		return table.find(state.picks, stageId) ~= nil
	end
	return state.unlocked[stageId] == true
end

local function goalLines(stage: StageConfig.Stage): { string }
	return {
		"WIN THE MATCH",
		`FINISH ABOVE {math.floor(stage.stars.health * 100)}% HEALTH`,
		`WIN IN {stage.stars.turns} TURNS OR LESS`,
	}
end

local function twistOf(stage: StageConfig.Stage): string
	if stage.wind == 0 then
		return "NO WIND"
	elseif stage.wind then
		return `WIND x{stage.wind}`
	elseif stage.fuel then
		return `FUEL x{stage.fuel}`
	elseif stage.startHealth then
		return `START AT {math.floor(stage.startHealth * 100)}% HEALTH`
	elseif stage.boss then
		return "BOSS TANK"
	end
	return string.upper(stage.map)
end

local function enemiesOf(stage: StageConfig.Stage): string
	if #stage.bots == 1 then
		local bot = stage.bots[1]
		return `{string.upper(bot.name)}  LV {bot.level}`
	end
	return `{#stage.bots} BOTS  LV {stage.bots[1].level}`
end

-- The first stage of the chapter not yet cleared, else the last one.
local function defaultStage(chapter: StageConfig.Chapter): string
	for _, stage in chapter.stages do
		if starsOf(stage.id) == 0 then
			return stage.id
		end
	end
	return chapter.stages[#chapter.stages].id
end

local function paintStars(holder: Instance?, count: number, unlit: Color3)
	for index = 1, 3 do
		local star = find(holder, `star_{index}`)
		if star and star:IsA("ImageLabel") then
			star.ImageColor3 = if index <= count then LIT else unlit
		end
	end
end

local function paintDetails(stageId: string)
	local view = root
	local stage = StageConfig.Get(stageId)
	if not view or not stage then
		return
	end
	local page = find(view, "campaign_page")
	local details = find(page, "details")
	setText(details, "stage_name", `{stage.id}  {string.upper(stage.name)}`)
	setText(details, "stage_blurb", string.upper(stage.blurb))
	local earned = starsOf(stageId)
	local goals = goalLines(stage)
	for index = 1, 3 do
		local row = find(details, `goal_{index}`)
		setText(row, "goal_text", goals[index])
		local star = find(row, "star")
		if star and star:IsA("ImageLabel") then
			star.ImageColor3 = if index <= earned then LIT else GOAL_UNLIT
		end
	end
	local reward = find(details, "reward")
	if reward and reward:IsA("GuiObject") then
		reward.Visible = earned == 0 and (stage.firstClear or 0) > 0
	end
	setText(details, "reward_text", `+{stage.firstClear or 0}`)
	local side = find(page, "side")
	setText(side, "enemy_text", enemiesOf(stage))
	setText(side, "twist_text", twistOf(stage))
	local play = find(side, "play_button")
	if play and play:IsA("GuiButton") then
		local open = unlocked(stageId)
		play.Active = open
		play.ImageColor3 = if open then GREEN else NODE_LOCKED
		setText(play, "button_text", if not open then "LOCKED" elseif earned > 0 then "REPLAY" else "PLAY")
	end
	for id, node in nodes do
		local glow = find(node, "glow")
		if glow and glow:IsA("GuiObject") then
			glow.Visible = id == stageId
		end
	end
end

local function paintCampaign()
	local view = root
	local chapter = StageConfig.Chapters[1]
	if not view or not chapter then
		return
	end
	local page = find(view, "campaign_page")
	local total = 0
	for _, stage in chapter.stages do
		total += starsOf(stage.id)
		local node = nodes[stage.id]
		if node then
			local open = unlocked(stage.id)
			local badge = find(node, "badge")
			if badge and badge:IsA("ImageLabel") then
				badge.ImageColor3 = if open then NODE_OPEN else NODE_LOCKED
			end
			setText(node, "number_text", stage.id)
			local number = find(node, "number_text")
			if number then
				number.Visible = open
			end
			local lock = find(node, "lock_icon")
			if lock then
				lock.Visible = not open
			end
			local boss = find(node, "boss_tag")
			if boss then
				boss.Visible = stage.boss == true
			end
			paintStars(find(node, "stars"), starsOf(stage.id), UNLIT)
		end
	end
	setText(page, "chapter_title", `CHAPTER 1: {string.upper(chapter.name)}`)
	setText(page, "total_text", `{total} / {#chapter.stages * 3}`)
	local claimed = state ~= nil and state.chests[chapter.id] == true
	setText(page, "chest_text", if claimed then "CHAPTER CLEARED!" else `CLEAR CHAPTER 1: +{chapter.chestMedals} MEDALS`)
	selected = selected or defaultStage(chapter)
	paintDetails(selected :: string)
end

local function resetIn(): string
	local now = os.time()
	return Format.ClockLong(86400 - now % 86400)
end

-- A daily card's difficulty is its hardest bot's skill; its art is its map's backdrop (`Backdrop_<map>` on the page).
-- Difficulty reads as gradient text in its own hue (a TextStyle preset), with no chip behind it.
local DIFFICULTY: { [string]: { text: string, style: string } } = {
	Easy = { text = "EASY", style = "Uncommon" },
	Normal = { text = "NORMAL", style = "Rare" },
	Hard = { text = "HARD", style = "Mythic" },
	Boss = { text = "BOSS", style = "Epic" },
}
local SKILL_RANK: { [string]: number } = { Easy = 1, Normal = 2, Hard = 3, Boss = 4 }

local function hardest(stage: StageConfig.Stage): string
	local best = "Easy"
	for _, bot in stage.bots do
		if (SKILL_RANK[bot.skill] or 0) > (SKILL_RANK[best] or 0) then
			best = bot.skill
		end
	end
	return best
end

local function paintChip(chip: Instance?, label: string, top: Color3?, bottom: Color3?)
	setText(chip, "chip_text", label)
	local gradient = chip and chip:FindFirstChildOfClass("UIGradient")
	if gradient and top and bottom then
		gradient.Color = ColorSequence.new(top, bottom)
	end
end

local function paintDaily()
	local view = root
	local current = state
	if not view or not current then
		return
	end
	local page = find(view, "daily_page")
	local done = 0
	for index, card in dailyCards do
		local stage = StageConfig.Get(current.picks[index] or "")
		card.Visible = stage ~= nil
		if not stage then
			continue
		end
		local cleared = current.dailyCleared[stage.id] == true
		done += if cleared then 1 else 0
		local banner = find(card, "banner")
		local art = page and page:GetAttribute(`Backdrop_{string.gsub(stage.map, " ", "")}`)
		if banner and banner:IsA("ImageLabel") and type(art) == "string" then
			banner.Image = art
		end
		setText(card, "name_text", string.upper(stage.name))
		local level = DIFFICULTY[hardest(stage)]
		local difficulty = find(find(card, "difficulty"), "chip_text")
		if difficulty and difficulty:IsA("TextLabel") then
			difficulty.Text = level.text
			TextStyle.Apply(difficulty, level.style)
		end
		setText(card, "enemy_text", `VS {enemiesOf(stage)}`)
		paintChip(find(card, "twist"), twistOf(stage))
		setText(card, "reward_text", `+{StageConfig.DailyMedalsFor(stage)}`)
		local reward = find(card, "reward")
		if reward then
			reward.Visible = not cleared
		end
		local badge = find(card, "cleared")
		if badge then
			badge.Visible = cleared
		end
		local ring = card:FindFirstChild("ring")
		if ring and ring:IsA("UIStroke") then
			ring.Color = if cleared then GREEN else Color3.fromRGB(21, 23, 28)
		end
		local play = find(card, "play_button")
		if play and play:IsA("ImageButton") then
			play.ImageColor3 = if cleared then BLUE else GREEN
			setText(play, "button_text", if cleared then "REPLAY" else "PLAY")
			-- Beside SKIP while the challenge is open; the whole width once it is cleared.
			play.Position = UDim2.fromScale(if cleared then 0.5 else PLAY_X, play.Position.Y.Scale)
			play.Size = UDim2.fromScale(if cleared then PLAY_WIDE else PLAY_NARROW, play.Size.Y.Scale)
		end
		local skip = find(card, "skip_button")
		if skip then
			skip.Visible = not cleared
			setText(skip, "button_text", "SKIP")
		end
	end
	local total = math.max(1, #current.picks)
	local fill = find(page, "fill")
	if fill and fill:IsA("GuiObject") then
		fill.Size = UDim2.fromScale(done / total, 1)
	end
	setText(page, "count_text", `{done} / {#current.picks}`)
	local glow = find(page, "chest_glow")
	if glow then
		glow.Visible = done >= total and not current.dailyChest
	end
	-- Today's prize for all three: its art on the chest, its name in the line (Medals where random items are off).
	local prize = StageConfig.DailyPrize(current.day)
	local random = Players.LocalPlayer:GetAttribute("PaidRandomAllowed") == true
	local item = if prize.kind == "Item" and prize.id then (CrateConfig.Items :: any)[prize.id] else nil
	local showItem = random and item ~= nil
	local medals = if prize.kind == "Medals" then prize.amount or 0 else StageConfig.DailyPrizeNoRandomMedals
	local prizeName = if showItem then `A {string.upper(item.name)}` else `{medals} MEDALS`
	local chestIcon = find(page, "chest_icon")
	local row = find(page, "chest_row")
	local key = if showItem then tostring(prize.id) else "Medals"
	local own = ImagesConfig.Reward(key)
	local art = if own ~= "" then own else row and row:GetAttribute(`Icon_{key}`)
	if chestIcon and chestIcon:IsA("ImageLabel") and type(art) == "string" then
		chestIcon.Image = art
	end
	setText(
		page,
		"chest_text",
		if current.dailyChest then "ALL CLEARED! NEW CHALLENGES TOMORROW"
			else `CLEAR ALL {StageConfig.DailyCount} TO WIN {prizeName}`
	)
	setText(page, "reset_text", `NEW IN {resetIn()}`)
end

local function dailyLeft(): number
	local current = state
	if not current then
		return 0
	end
	local left = 0
	for _, id in current.picks do
		if not current.dailyCleared[id] then
			left += 1
		end
	end
	return left
end

-- PLAY stops counting today's challenges once the Play menu has been opened; the DAILY tab keeps its count.
local function playCount(): number
	local seen = Loader.SeenController
	if state and seen and seen:DailySeen(state.day) then
		return 0
	end
	return dailyLeft()
end

-- The count shows on the DAILY tab and on the home page's DAILY row.
local function paintBadges()
	local left = dailyLeft()
	for _, name in { "tab_daily", "link_daily" } do
		local daily = find(root, name)
		local badge = daily and daily:FindFirstChild("badge")
		if badge and badge:IsA("GuiObject") then
			Badge.Set(badge, left)
		end
	end
end

local function paint()
	paintCampaign()
	paintDaily()
	paintBadges()
end

local function notify(text: string)
	Sfx.Play("ErrorSound")
	local notes = Loader.NotificationController
	if notes then
		notes:Show(text, "warn")
	end
end

-- Why `stageId` can't be played from here, or nil; the server still checks it (and says why) when it can.
local function blocked(stageId: string): string?
	local player = Players.LocalPlayer
	if not StageConfig.IsDaily(stageId) and not StageConfig.CampaignOpen then
		return "The Campaign is coming soon!"
	elseif not state then
		return "Still loading your progress - try again in a second"
	elseif GuideGate.Busy(player) then
		return "Finish the tutorial first"
	elseif player:GetAttribute(IN_MATCH_ATTRIBUTE) == true then
		return "You're in a match - finish it first"
	elseif player:GetAttribute("QueueMode") ~= nil then
		return "Leave the queue first"
	elseif Loader.PartyController and Loader.PartyController:InParty() then
		return if StageConfig.IsDaily(stageId)
			then "Daily Challenges are solo - leave your party to play"
			else "The Campaign is solo - leave your party to play"
	elseif not unlocked(stageId) then
		local chapter, index = StageConfig.ChapterOf(stageId)
		local before = if chapter and index and index > 1 then chapter.stages[index - 1] else nil
		return if before then `Clear {before.id} {before.name} first` else "That stage is still locked"
	end
	return nil
end

local function play(stageId: string)
	local reason = blocked(stageId)
	if reason then
		notify(reason)
		return
	end
	Sfx.Play("UI_Pop")
	PlayStage:Fire({ id = stageId })
	LobbyPanels.Close(MODES_PANEL)
end

-- The Play menu shows the CAMPAIGN or DAILY page: fresh progress, and the daily countdown while it is up.
local timerToken = 0
function CampaignController:Refresh()
	RequestStages:Fire({})
	paint()
	timerToken += 1
	local mine = timerToken
	local page = find(root, "daily_page")
	task.spawn(function()
		while mine == timerToken and page and page.Visible do
			setText(page, "reset_text", `NEW IN {resetIn()}`)
			task.wait(1)
		end
	end)
end

-- Today's daily challenges not yet cleared, or 0 once the Play menu has been opened today (the PLAY badge).
function CampaignController:DailyLeft(): number
	return playCount()
end

function CampaignController:Show()
	local menu = Loader.PlayHereController
	if menu then
		menu:ShowTab("Campaign")
	end
end

-- Opens straight on the Daily Challenges (the Quests panel's CHALLENGES button).
function CampaignController:ShowDaily()
	local menu = Loader.PlayHereController
	if menu then
		menu:ShowTab("Daily")
	end
end

local function connect(button: Instance?, onClick: () -> ())
	if button and button:IsA("GuiButton") then
		UiMotion.Button(button)
		janitor:Add(button.Activated:Connect(onClick), "Disconnect")
	end
end

-- Really back in the lobby: InMatch clears as the results screen opens, while the old match still holds the player,
-- so a replay asked for then would be refused. The arena and the doors say when it has truly let go.
local function lobbyClear(): boolean
	local player = Players.LocalPlayer
	local doors = Loader.TransitionController
	return player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true
		and not ArenaContext.inArena
		and (doors == nil or doors:IsOpen())
		and LobbyPanels.Current() == nil
end

local function hideResult()
	resultToken += 1
	skipFor = nil
	if resultRoot then
		resultRoot.Visible = false
	end
	if resultShade then
		resultShade.Visible = false
	end
	UiFocus.Unfocus(RESULT_FOCUS)
end

-- Lays out the popup's row of buttons, left to right, centred: whichever of OK, the second button and SKIP show.
local function layoutButtons(view: Instance)
	local row: { GuiObject } = {}
	for _, name in { "ok_button", "next_button", "skip_button" } do
		local button = find(view, name)
		if button and button:IsA("GuiObject") and button.Visible then
			table.insert(row, button)
		end
	end
	local gap = 0.03
	local width = 0
	for _, button in row do
		width += button.Size.X.Scale
	end
	width += gap * (#row - 1)
	local x = 0.5 - width / 2
	for _, button in row do
		button.Position = UDim2.fromScale(x + button.Size.X.Scale / 2, button.Position.Y.Scale)
		x += button.Size.X.Scale + gap
	end
end

-- The stars earned pop in one by one, after the match is over and the lobby is free.
local function showResult(data: any)
	local view = resultRoot
	local stage = StageConfig.Get(if type(data.id) == "string" then data.id else "")
	if not view or not stage then
		return
	end
	resultToken += 1
	local mine = resultToken
	task.spawn(function()
		local giveUp = os.clock() + RESULT_GIVE_UP_SECONDS
		local function turn(): boolean
			return lobbyClear() and LobbyPace.Ready(RESULT_MOMENT)
		end
		while mine == resultToken and os.clock() < giveUp and not turn() do
			task.wait(0.5)
		end
		if mine ~= resultToken or not turn() then
			return
		end
		LobbyPace.Shown(RESULT_MOMENT)
		local won = data.won == true
		local earned = if type(data.stars) == "number" then data.stars else 0
		local daily = StageConfig.IsDaily(stage.id)
		local noun = if daily then "CHALLENGE" else "STAGE"
		local title = find(view, "result_title")
		if title and title:IsA("TextLabel") then
			title.Text = if won then `{noun} CLEARED!` else `{noun} FAILED`
			TextStyle.Apply(title, if won then "White" else "Red")
		end
		local skippable = not won and daily and data.skipped ~= true
		local tip = find(view, "tip_text")
		if tip then
			tip.Visible = not won
			tip.Text = if daily then `WIN IT FOR +{StageConfig.DailyMedalsFor(stage)} MEDALS` else "TRY A DIFFERENT WEAPON OR ANGLE!"
		end
		local skip = find(view, "skip_button")
		if skip then
			skip.Visible = skippable
		end
		skipFor = if skippable then stage.id else nil
		resultDaily = daily
		-- A campaign stage shows its number; a daily challenge's id is internal, so just its name.
		local label = if StageConfig.IsDaily(stage.id) then `DAILY: {string.upper(stage.name)}` else `{stage.id}  {string.upper(stage.name)}`
		setText(view, "stage_text", label)
		local medals = if type(data.medals) == "number" then data.medals else 0
		local reward = find(view, "reward")
		if reward then
			reward.Visible = medals > 0
		end
		setText(view, "reward_text", `+{Format.Comma(medals)}`)
		local chest = find(view, "chest_text")
		if chest then
			chest.Visible = data.chest == true
			chest.Text = if StageConfig.IsDaily(stage.id) then "ALL DAILY CHALLENGES CLEARED!" else "CHAPTER CLEARED!"
		end
		local chapter = chapterOf(stage.id)
		nextStage = nil
		if chapter and won then
			for index, other in chapter.stages do
				if other.id == stage.id and chapter.stages[index + 1] then
					nextStage = chapter.stages[index + 1].id
				end
			end
		end
		-- A lost stage can be tried again, and a daily challenge played again; a won campaign stage leads on.
		local replay = not won or StageConfig.IsDaily(stage.id)
		local nextButton = find(view, "next_button")
		if nextButton then
			nextButton.Visible = nextStage ~= nil or replay
			setText(
				nextButton,
				"button_text",
				if not won then "TRY AGAIN" elseif nextStage then "NEXT STAGE" else "PLAY AGAIN"
			)
		end
		if replay and not nextStage then
			nextStage = stage.id
		end
		layoutButtons(view)
		paintStars(view, 0, UNLIT)
		-- The lobby blurs and its HUD slides away, so the result has the whole screen.
		UiFocus.Focus(RESULT_FOCUS, hideResult)
		if resultShade then
			resultShade.Visible = true
		end
		view.Visible = true
		UiMotion.Open(view)
		Sfx.Play(if won then "Reveal_Chime" else "UI_Close")
		if not won then
			UiMotion.Shake(view)
		end
		for index = 1, earned do
			task.wait(STAR_GAP)
			if mine ~= resultToken then
				return
			end
			local star = find(view, `star_{index}`)
			if star and star:IsA("ImageLabel") then
				star.ImageColor3 = LIT
				UiMotion.Pop(star, STAR_POP)
				Sfx.Play("Card_Flip", 0.6, 1 + index * 0.12)
			end
		end
	end)
end

local function bindResult(gui: Instance)
	local view = gui:FindFirstChild("StageResult")
	if not view or not view:IsA("GuiObject") then
		return
	end
	resultRoot = view
	view.Visible = false
	local rays = find(view, "rays")
	if rays and rays:IsA("GuiObject") then
		janitor:Add(RunService.RenderStepped:Connect(function(dt: number)
			if view.Visible then
				rays.Rotation = (rays.Rotation + dt * 20) % 360
			end
		end), "Disconnect")
	end
	local shade = gui:FindFirstChild("result_shade")
	if shade and shade:IsA("GuiObject") then
		resultShade = shade
		shade.Visible = false
	end
	connect(find(view, "ok_button"), function()
		local daily = resultDaily
		hideResult()
		if daily then
			CampaignController:ShowDaily()
		end
	end)
	-- The popup stays up through the purchase prompt; onState closes it once the skip has cleared the challenge.
	connect(find(view, "skip_button"), function()
		local stageId = skipFor
		if stageId then
			Sfx.Play("UI_Pop")
			PromptProduct:Fire({ kind = "dailySkip", id = stageId })
		end
	end)
	connect(find(view, "next_button"), function()
		local stageId = nextStage
		hideResult()
		if stageId then
			play(stageId)
		end
	end)
end

local function bindNodes(page: Instance)
	local holder = find(page, "nodes")
	local template: GuiObject? = nil
	local children: { Instance } = if holder then holder:GetChildren() else {}
	for _, node in children do
		if node.Name ~= "stage_node" or not node:IsA("GuiObject") then
			continue
		end
		if template then
			node:Destroy()
		else
			template = node
		end
	end
	local chapter = StageConfig.Chapters[1]
	if not template or not chapter then
		log:WarnOnce(
			"stage_node",
			"%s has no stage_node template or StageConfig has no chapter 1; the campaign map is empty",
			MODES_GUI
		)
		return
	end
	for index, stage in chapter.stages do
		local node = if index == 1 then template else template:Clone()
		node.LayoutOrder = index
		node.Parent = holder
		nodes[stage.id] = node
		connect(node, function()
			Sfx.Play("UI_Pop")
			selected = stage.id
			paintDetails(stage.id)
		end)
	end
end

local function bindDaily(page: Instance)
	local holder = find(page, "cards")
	local template: GuiObject? = nil
	local children: { Instance } = if holder then holder:GetChildren() else {}
	for _, card in children do
		if card.Name ~= "daily_card" or not card:IsA("GuiObject") then
			continue
		end
		if template then
			card:Destroy()
		else
			template = card
		end
	end
	if not template then
		return
	end
	for index = 1, StageConfig.DailyCount do
		local card = if index == 1 then template else template:Clone()
		card.LayoutOrder = index
		card.Parent = holder
		table.insert(dailyCards, card)
		connect(find(card, "play_button"), function()
			local current = state
			local id = current and current.picks[index]
			if id then
				play(id)
			end
		end)
		connect(find(card, "skip_button"), function()
			local current = state
			local id = current and current.picks[index]
			if current and id and not current.dailyCleared[id] then
				Sfx.Play("UI_Pop")
				PromptProduct:Fire({ kind = "dailySkip", id = id })
			end
		end)
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(MODES_GUI)
	local view = find(gui, "background")
	if not view or not find(view, "campaign_page") then
		log:WarnOnce(
			"campaign_page",
			"%s/.../background/campaign_page is missing; the campaign page is not bound",
			MODES_GUI
		)
		return false
	end
	root = view
	bindNodes(find(view, "campaign_page"))
	bindDaily(find(view, "daily_page"))
	bindResult(ClientReady.WaitForGui(RESULT_GUI))
	local soon = find(find(view, "campaign_page"), "coming_soon")
	if soon then
		soon.Visible = not StageConfig.CampaignOpen
	end
	connect(find(soon, "daily_button"), function()
		CampaignController:ShowDaily()
	end)
	connect(find(find(view, "side"), "play_button"), function()
		if selected then
			play(selected)
		end
	end)
	return true
end

local function onState(data: any)
	if type(data) ~= "table" or type(data.stars) ~= "table" or type(data.unlocked) ~= "table" then
		return
	end
	state = {
		stars = data.stars,
		chests = if type(data.chests) == "table" then data.chests else {},
		unlocked = data.unlocked,
		day = tonumber(data.day) or 0,
		picks = if type(data.picks) == "table" then data.picks else {},
		dailyCleared = if type(data.dailyCleared) == "table" then data.dailyCleared else {},
		dailyChest = data.dailyChest == true,
	}
	paint()
	local skipped = skipFor
	if skipped and type(data.dailyCleared) == "table" and data.dailyCleared[skipped] then
		hideResult()
		CampaignController:ShowDaily()
	end
end

function CampaignController:Init() end

function CampaignController:Start()
	if not bind() then
		return
	end
	janitor:Add(StageState.OnClientEvent:Connect(onState), "Disconnect")
	janitor:Add(LobbyPanels.Changed:Connect(function(name: string?)
		local seen = Loader.SeenController
		if name == MODES_PANEL and state and seen then
			seen:MarkDaily(state.day)
		end
	end), "Disconnect")
	janitor:Add(StageResult.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			showResult(data)
		end
	end), "Disconnect")
	PullRetry.Run(RequestStages, function(): boolean
		return state ~= nil
	end, "CampaignController")
end

return CampaignController
