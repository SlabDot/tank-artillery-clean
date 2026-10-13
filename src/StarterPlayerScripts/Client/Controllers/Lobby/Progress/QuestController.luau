--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Signal = require("@game/ReplicatedStorage/Packages/Signal")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local QuestConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/QuestConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local PullRetry = require("@game/ReplicatedStorage/Shared/Util/Core/PullRetry")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local LobbyPanels = require("../LobbyPanels")
local UiMotion = require("../../Core/Ui/UiMotion")
local Badge = require("../../Core/Ui/Badge")

local QuestStatePacket = Packet("QuestState")
local RequestQuests = Packet("RequestQuests")
local FunnelStep = Packet("FunnelStep")
local ClaimQuest = Packet("ClaimQuest")
local SkipQuest = Packet("SkipQuest")
local CompleteAllQuests = Packet("CompleteAllQuests")
local ResetDailyQuests = Packet("ResetDailyQuests")

local PANEL_NAME = "Quests"
local GUI_NAME = "LobbyQuests"
local ROOT_NAME = "Quests"
local BAR_NAME = "ProgressBar/barbkg"
local MASK_EDGE = 0.496
local CONFIRM_SECONDS = 3
local TICK_SECONDS = 1
-- The tabs behave like the Settings tabs: the open one swaps to its `ActiveImage` attribute and shows its
-- `ActiveOutline`, the others darken and shrink a little.
local INACTIVE_TAB_TINT = 0.35
local INACTIVE_TAB_SCALE = 0.92
local TAB_SECONDS = 0.15
local ACTIVE_IMAGE_ATTRIBUTE = "ActiveImage"
local ACTIVE_OUTLINE_NAME = "ActiveOutline"
local SLIDER_NAME = "quest_tabs"
local SLIDER_FADE = 0.35
local SLIDER_GAP = 0.02
-- With a single board left there are no tabs, and the list takes these authored attributes to fill their space.
local SOLO_POSITION_ATTRIBUTE = "SoloPosition"
local SOLO_SIZE_ATTRIBUTE = "SoloSize"
local TABS: { { board: string, button: string, text: string } } = {
	{ board = "Daily", button = "quest_button_1", text = "DAILY" },
	{ board = "Beginner", button = "quest_button_2", text = "BEGINNER %d/%d" },
}
local BOARD_TITLES: { [string]: string } = { Daily = "DAILY QUESTS", Beginner = "BEGINNER QUESTS" }
-- Every quest kind so far is made progress on in matches, so GO opens the Play menu.
local PLAY_PANEL = "GameModes"
-- The Beginner tab goes away once every one of its quests is claimed.
local FINITE_BOARD = "Beginner"
local DONE_TINT = Color3.fromRGB(120, 120, 130)
local REWARD_TEXT = "+%s"
local POLICY_ATTRIBUTE = "PaidRandomAllowed"
local MEDAL_IMAGE_ATTRIBUTE = "MedalImage"
-- A claim throws medal coins from the row toward the medal counter at the top of the screen.
local COIN_COUNT = 7
local COIN_SECONDS = 0.6
local COIN_BURST_SECONDS = 0.18
local COIN_STAGGER = 0.05
local COIN_SPREAD = 60
local COIN_TARGET = Vector2.new(0.5, 0.04)
-- Claimed quests leave the list once their coins have flown.
local LEAVE_SECONDS = 0.8
-- Once every daily quest is claimed, the complete-all bar offers a fresh set instead.
local RESET_TITLE = "NEW DAILY QUESTS"
local RESET_SUB = "Swap in a fresh set of daily quests right now"

export type QuestRow = {
	id: string,
	text: string,
	kind: string?,
	progress: number,
	target: number,
	complete: boolean,
	claimed: boolean,
	locked: boolean,
	skipCost: number,
	rewards: { medals: number, item: string? },
}

export type BoardState = {
	title: string,
	quests: { QuestRow },
	completeAllCost: number,
	resetsAt: number?,
	resetCost: number?,
}

export type QuestState = { boards: { Daily: BoardState?, Beginner: BoardState? } }

type Tab = {
	board: string,
	button: GuiButton,
	color: Color3,
	image: string,
	scale: UIScale,
	text: TextLabel?,
	label: string,
}
type Row = { frame: GuiObject, quest: QuestRow, janitor: any, tint: Color3, breathing: boolean }

local QuestController = {}
QuestController.Changed = Signal.new()

local janitor = Janitor.new()
local rows: { [string]: Row } = {}
local root: GuiObject? = nil
local list: ScrollingFrame? = nil
local listHome: { position: UDim2, size: UDim2 }? = nil
local rowTemplate: GuiObject? = nil
local coinTemplate: GuiObject? = nil
local tabs: { Tab } = {}
local allButton: GuiButton? = nil
local allText: TextLabel? = nil
local allLabel: GuiObject? = nil
local allTitle: TextLabel? = nil
local allSub: TextLabel? = nil
local allTitleText = ""
local allSubText = ""
local leaving: { [string]: boolean } = {}
local resetLabel: GuiObject? = nil
local boardTitle: TextLabel? = nil
local timeLabel: TextLabel? = nil
local latest: QuestState? = nil
local selected = "Daily"
local confirming: string? = nil
local refreshAsked = 0

local function child(parent: Instance?, name: string, className: string): any
	local found = parent and parent:FindFirstChild(name)
	return if found and found:IsA(className) then found else nil
end

local function setText(target: TextLabel?, text: string)
	if target then
		target.Text = text
	end
end

local function currentBoard(): BoardState?
	local state = latest
	return if state then (state.boards :: any)[selected] else nil
end

local function hasUnclaimed(quests: { QuestRow }): boolean
	for _, quest in quests do
		if type(quest) == "table" and not quest.claimed then
			return true
		end
	end
	return false
end

-- The price of a new set of daily quests, while the bar offers one.
local function resetPrice(board: BoardState?): number?
	if selected ~= "Daily" or not board or type(board.quests) ~= "table" or hasUnclaimed(board.quests) then
		return nil
	end
	return tonumber(board.resetCost)
end

local function barMask(bar: Instance?): UIGradient?
	local fill = bar and bar:FindFirstChild("BarMoving")
	if not fill or not fill:IsA("GuiObject") then
		return nil
	end
	local mask = fill:FindFirstChildOfClass("UIGradient")
	if not mask then
		mask = UiTheme.New("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.494, 0),
				NumberSequenceKeypoint.new(0.498, 1),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, fill)
	end
	return mask
end

-- Medals are a premium spend, so the first press only arms the button and a second press within the window buys.
local function confirmed(key: string, label: TextLabel?, cost: number): boolean
	if confirming == key then
		confirming = nil
		return true
	end
	confirming = key
	setText(label, "SURE?")
	task.delay(CONFIRM_SECONDS, function()
		if confirming == key then
			confirming = nil
			setText(label, Format.Comma(cost))
		end
	end)
	return false
end

-- Rows are kept per quest and repainted in place: rebuilding them on every state update reset the hover and
-- press feedback under the mouse and made the list flash.
local function buildRow(key: string): Row
	local frame = (rowTemplate :: GuiObject):Clone()
	local row: Row = {
		frame = frame,
		quest = nil :: any,
		janitor = Janitor.new(),
		tint = if frame:IsA("ImageLabel") then frame.ImageColor3 else Color3.new(1, 1, 1),
		breathing = false,
	}
	row.janitor:Add(frame, "Destroy")

	local claim: GuiButton? = child(frame, "claim_button", "GuiButton")
	if claim then
		row.janitor:Add(claim.Activated:Connect(function()
			ClaimQuest:Fire({ board = selected, questId = row.quest.id })
		end), "Disconnect")
	end
	local go: GuiButton? = child(frame, "go_button", "GuiButton")
	if go then
		setText(child(go, "button_text", "TextLabel"), "GO!")
		row.janitor:Add(go.Activated:Connect(function()
			Sfx.Play("UI_Pop")
			LobbyPanels.Open(PLAY_PANEL)
		end), "Disconnect")
	end
	local buy: GuiButton? = child(frame, "buy_button", "GuiButton")
	if buy then
		local moneyText = child(buy, "money_text", "TextLabel")
		row.janitor:Add(buy.Activated:Connect(function()
			if confirmed(key, moneyText, row.quest.skipCost) then
				SkipQuest:Fire({ board = selected, questId = row.quest.id })
			end
		end), "Disconnect")
	end
	rows[key] = row
	return row
end

-- A crate reward shows the crate; an account that may not get random items is paid Medals for it instead.
local function paintReward(frame: Instance, rewards: { [string]: any })
	local icon: ImageLabel? = child(frame, "reward_icon", "ImageLabel")
	if icon and icon:GetAttribute(MEDAL_IMAGE_ATTRIBUTE) == nil then
		icon:SetAttribute(MEDAL_IMAGE_ATTRIBUTE, icon.Image)
	end
	local itemId = if type(rewards.item) == "string" then rewards.item else nil
	local item = itemId and CrateConfig.Items[itemId]
	local allowed = Players.LocalPlayer:GetAttribute(POLICY_ATTRIBUTE) == true
	local medals = tonumber(rewards.medals) or 0
	if itemId and not allowed then
		medals += QuestConfig.NoRandomMedals[itemId] or 0
	end
	local label = child(frame, "reward_text", "TextLabel")
	if item and itemId and allowed then
		setText(label, string.upper(item.name))
		if icon then
			icon.Image = ImagesConfig.Reward(itemId)
		end
		return
	end
	setText(label, string.format(REWARD_TEXT, Format.Comma(medals)))
	local medalImage = icon and icon:GetAttribute(MEDAL_IMAGE_ATTRIBUTE)
	if icon and type(medalImage) == "string" then
		icon.Image = medalImage
	end
end

local function paintRow(quest: QuestRow, order: number)
	if not rowTemplate or not list then
		return
	end
	local key = `{selected}:{quest.id}`
	local row = rows[key] or buildRow(key)
	row.quest = quest
	local frame = row.frame
	frame.Name = `quest_{quest.id}`
	frame.LayoutOrder = order

	local target = math.max(1, quest.target)
	local progress = math.clamp(quest.progress, 0, target)
	setText(child(frame, "quest_title", "TextLabel"), string.upper(quest.text))
	-- Each kind's art is an attribute on the authored icon, named after the kind.
	local icon = child(frame, "quest_icon", "ImageLabel")
	local art = icon and type(quest.kind) == "string" and icon:GetAttribute(quest.kind)
	if icon and type(art) == "string" then
		icon.Image = art
	end
	local bar = frame:FindFirstChild(BAR_NAME)
	local mask = barMask(bar)
	if mask then
		mask.Offset = Vector2.new(progress / target - MASK_EDGE, 0)
	end
	local fill = bar and bar:FindFirstChild("BarMoving")
	setText(fill and child(fill, "progress_text", "TextLabel"), `{Format.Comma(progress)}/{Format.Comma(target)}`)

	paintReward(frame, if type(quest.rewards) == "table" then quest.rewards else {})
	local done = child(frame, "done_icon", "GuiObject")
	if done then
		done.Visible = quest.claimed
	end
	if frame:IsA("ImageLabel") then
		frame.ImageColor3 = if quest.claimed then DONE_TINT else row.tint
	end

	local claim: GuiButton? = child(frame, "claim_button", "GuiButton")
	local claimable = quest.complete and not quest.claimed
	if claim then
		claim.Visible = claimable
		-- The label pulses, not the button: the button's own scale belongs to the hover and press feedback.
		local label = child(claim, "button_text", "GuiObject")
		if claimable and label and not row.breathing then
			row.breathing = true
			UiMotion.Breathe(label)
		end
	end
	local go = child(frame, "go_button", "GuiObject")
	if go then
		go.Visible = not quest.locked and not quest.complete
	end
	local buy = child(frame, "buy_button", "GuiObject")
	if buy then
		buy.Visible = not quest.complete and not quest.locked
		if confirming ~= key then
			setText(child(buy, "money_text", "TextLabel"), Format.Comma(quest.skipCost))
		end
	end
	frame.Parent = list
end

local function paintTimer()
	local board = currentBoard()
	local resetsAt = if board and type(board.resetsAt) == "number" then board.resetsAt else nil
	local shown = selected == "Daily" and resetsAt ~= nil
	setText(boardTitle, BOARD_TITLES[selected] or "")
	if resetLabel then
		resetLabel.Visible = shown
	end
	if timeLabel then
		timeLabel.Visible = shown
	end
	if not shown or not resetsAt then
		return
	end
	local left = resetsAt - workspace:GetServerTimeNow()
	setText(timeLabel, Format.ClockLong(left))
	if left <= 0 and refreshAsked ~= resetsAt then
		refreshAsked = resetsAt
		RequestQuests:Fire({})
	end
end

local function questsOf(board: string): { QuestRow }
	local state = latest
	local found = if state then (state.boards :: any)[board] else nil
	return if found and type(found.quests) == "table" then found.quests else {}
end

local function claimableCount(quests: { QuestRow }): number
	local count = 0
	for _, quest in quests do
		if type(quest) == "table" and quest.complete and not quest.claimed then
			count += 1
		end
	end
	return count
end

local function claimedCount(quests: { QuestRow }): number
	local count = 0
	for _, quest in quests do
		if type(quest) == "table" and quest.claimed then
			count += 1
		end
	end
	return count
end

-- The Play menu's slider: the tabs share the authored `quest_tabs` track, a green `pill` glides under the open one
-- and the others fade back. CHALLENGES (a link to the Daily Challenges) keeps the last slot.
local function paintSlider(track: Instance, finished: boolean)
	local slots: { GuiObject } = {}
	for _, tab in tabs do
		local button = tab.button :: GuiObject
		button.Visible = not (finished and tab.board == FINITE_BOARD)
		if button.Visible then
			table.insert(slots, button)
		end
	end
	local link = track:FindFirstChild("challenges_button")
	if link and link:IsA("GuiObject") then
		table.insert(slots, link)
	end
	local pill = track:FindFirstChild("pill")
	local info = TweenInfo.new(TAB_SECONDS, Enum.EasingStyle.Quint)
	for index, button in slots do
		button.Position = UDim2.fromScale((index - 0.5) / #slots, 0.5)
		button.Size = UDim2.fromScale(1 / #slots, 1)
	end
	for _, tab in tabs do
		local button = tab.button :: GuiObject
		local active = tab.board == selected
		local fade = if active then 0 else SLIDER_FADE
		for _, part in button:GetDescendants() do
			if part:IsA("TextLabel") then
				part.TextTransparency = fade
			elseif part:IsA("ImageLabel") then
				part.ImageTransparency = fade
			end
		end
		if active and pill and pill:IsA("GuiObject") then
			pill.Size = UDim2.fromScale(1 / #slots - SLIDER_GAP, pill.Size.Y.Scale)
			TweenService:Create(pill, info, { Position = button.Position }):Play()
		end
		if tab.board == FINITE_BOARD then
			setText(tab.text, string.format(tab.label, claimedCount(questsOf(FINITE_BOARD)), #questsOf(FINITE_BOARD)))
		end
		local badge = button:FindFirstChild("badge")
		if badge and badge:IsA("GuiObject") and Badge.Set(badge, claimableCount(questsOf(tab.board))) then
			Sfx.Play("UI_Pop")
		end
	end
	local challengeBadge = link and link:FindFirstChild("badge")
	local campaign = Loader.CampaignController
	if challengeBadge and challengeBadge:IsA("GuiObject") and campaign then
		Badge.Set(challengeBadge, campaign:DailyLeft())
	end
end

local function paintTabs()
	local finite = questsOf(FINITE_BOARD)
	local finished = #finite == 0 or claimedCount(finite) >= #finite
	if finished and selected == FINITE_BOARD then
		selected = TABS[1].board
	end
	local first = tabs[1]
	local track = first and (first.button :: Instance).Parent
	if track and track.Name == SLIDER_NAME then
		paintSlider(track, finished)
		return
	end
	local info = TweenInfo.new(TAB_SECONDS, Enum.EasingStyle.Quad)
	for _, tab in tabs do
		local active = tab.board == selected
		local button = tab.button :: any
		button.Visible = not finished
		local activeImage = button:GetAttribute(ACTIVE_IMAGE_ATTRIBUTE)
		if button:IsA("ImageButton") then
			if type(activeImage) == "string" then
				button.Image = if active then activeImage else tab.image
			end
			local color = if active then tab.color else tab.color:Lerp(Color3.new(0, 0, 0), INACTIVE_TAB_TINT)
			TweenService:Create(button, info, { ImageColor3 = color }):Play()
		end
		local outline = button:FindFirstChild(ACTIVE_OUTLINE_NAME)
		if outline and outline:IsA("UIStroke") then
			outline.Enabled = active
		end
		TweenService:Create(tab.scale, info, { Scale = if active then 1 else INACTIVE_TAB_SCALE }):Play()
		if tab.board == FINITE_BOARD then
			setText(tab.text, string.format(tab.label, claimedCount(finite), #finite))
		end
	end
	local scroll, home = list, listHome
	if scroll and home then
		local soloPosition = scroll:GetAttribute(SOLO_POSITION_ATTRIBUTE)
		local soloSize = scroll:GetAttribute(SOLO_SIZE_ATTRIBUTE)
		local solo = finished and typeof(soloPosition) == "UDim2" and typeof(soloSize) == "UDim2"
		scroll.Position = if solo then soloPosition :: UDim2 else home.position
		scroll.Size = if solo then soloSize :: UDim2 else home.size
	end
end

local function flyCoin(coin: GuiObject, from: Vector2, to: Vector2, delay: number)
	local scatter = Vector2.new(math.random(-COIN_SPREAD, COIN_SPREAD), math.random(-COIN_SPREAD, COIN_SPREAD) / 2)
	coin.Position = UDim2.fromOffset(from.X, from.Y)
	local burst = TweenInfo.new(COIN_BURST_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(coin, burst, { Position = UDim2.fromOffset(from.X + scatter.X, from.Y + scatter.Y) }):Play()
	task.delay(COIN_BURST_SECONDS + delay, function()
		local fly = TweenInfo.new(COIN_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local tween = TweenService:Create(coin, fly, { Position = UDim2.fromOffset(to.X, to.Y) })
		tween.Completed:Once(function()
			coin:Destroy()
		end)
		tween:Play()
	end)
end

-- Clones of the authored `coin` burst out of the claimed row and fly up to where the medal counter sits.
local function burstFrom(row: GuiObject)
	local template = coinTemplate
	local gui = row:FindFirstAncestorWhichIsA("ScreenGui")
	if not template or not gui then
		return
	end
	local from = row.AbsolutePosition + row.AbsoluteSize / 2
	local screen = gui.AbsoluteSize
	local to = Vector2.new(screen.X * COIN_TARGET.X, screen.Y * COIN_TARGET.Y)
	Sfx.Play("Collect")
	Sfx.Play("CoinPickup")
	for index = 1, COIN_COUNT do
		local coin = template:Clone()
		coin.AnchorPoint = Vector2.new(0.5, 0.5)
		coin.Visible = true
		coin.Parent = gui
		flyCoin(coin, from, to, (index - 1) * COIN_STAGGER)
	end
end

-- The shown board now holds none of the quests it held before (a new set of daily quests).
local function swappedSet(previous: QuestState?, current: QuestState): boolean
	local before = if previous then (previous.boards :: any)[selected] else nil
	local now = (current.boards :: any)[selected]
	if not before or not now or type(before.quests) ~= "table" or type(now.quests) ~= "table" then
		return false
	end
	local ids: { [string]: boolean } = {}
	for _, quest in before.quests do
		if type(quest) == "table" then
			ids[tostring(quest.id)] = true
		end
	end
	for _, quest in now.quests do
		if type(quest) == "table" and ids[tostring(quest.id)] then
			return false
		end
	end
	return #now.quests > 0
end

-- Quests on the shown board that the latest state claimed and the previous one had not.
local function newlyClaimed(previous: QuestState?, current: QuestState): { string }
	local before: { [string]: boolean } = {}
	local board = if previous then (previous.boards :: any)[selected] else nil
	for _, quest in if board and type(board.quests) == "table" then board.quests else {} do
		if type(quest) == "table" and type(quest.id) == "string" then
			before[quest.id] = quest.claimed == true
		end
	end
	local ids = {}
	local now = (current.boards :: any)[selected]
	for _, quest in if now and type(now.quests) == "table" then now.quests else {} do
		if type(quest) == "table" and quest.claimed and before[quest.id] == false then
			table.insert(ids, quest.id)
		end
	end
	return ids
end

local function paint()
	paintTabs()

	local board = currentBoard()
	local quests = if board and type(board.quests) == "table" then board.quests else {}
	local order = 0
	local shown: { [string]: boolean } = {}
	for _, quest in quests do
		if type(quest) ~= "table" or type(quest.id) ~= "string" or type(quest.target) ~= "number" then
			continue
		end
		local key = `{selected}:{quest.id}`
		if not quest.claimed or leaving[key] then
			order += 1
			shown[key] = true
			paintRow(quest, order)
		end
	end
	for key, row in rows do
		if not shown[key] then
			rows[key] = nil
			row.janitor:Destroy()
		end
	end

	local resetCost = resetPrice(board)
	local shownBar = hasUnclaimed(quests) or resetCost ~= nil
	if allButton then
		allButton.Visible = shownBar
	end
	if allLabel then
		allLabel.Visible = shownBar
	end
	setText(allTitle, if resetCost then RESET_TITLE else allTitleText)
	setText(allSub, if resetCost then RESET_SUB else allSubText)
	local cost = resetCost or (if board then tonumber(board.completeAllCost) or 0 else 0)
	if confirming ~= `{selected}:{if resetCost then "reset" else "all"}` then
		setText(allText, Format.Comma(cost))
	end
	paintTimer()
end

function QuestController:GetState(): QuestState?
	return latest
end

-- Quests finished and not yet claimed, on every board (the count on the QUESTS badge).
function QuestController:ClaimableCount(): number
	local state = self:GetState()
	local boards = if state then (state :: any).boards else nil
	local count = 0
	for _, board in (if type(boards) == "table" then boards else {}) do
		for _, quest in (if type(board) == "table" and type(board.quests) == "table" then board.quests else {}) do
			if type(quest) == "table" and quest.complete and not quest.claimed then
				count += 1
			end
		end
	end
	return count
end

function QuestController:HasClaimable(): boolean
	local state = self:GetState()
	local boards = if state then (state :: any).boards else nil
	if type(boards) ~= "table" then
		return false
	end
	for _, board in boards do
		for _, quest in (if type(board) == "table" and type(board.quests) == "table" then board.quests else {}) do
			if type(quest) == "table" and quest.complete and not quest.claimed then
				return true
			end
		end
	end
	return false
end

function QuestController:IsOpen(): boolean
	return root ~= nil and root.Visible
end

function QuestController:SelectBoard(board: string)
	local changed = board ~= selected
	selected = board
	confirming = nil
	if self:IsOpen() then
		paint()
		if changed and list then
			UiMotion.StaggerChildren(list)
		end
	end
end

-- Brings the first card with CLAIM showing into view.
local function scrollToClaimable()
	local scroll = list
	if not scroll then
		return
	end
	task.defer(function()
		local first: GuiObject? = nil
		for _, card in scroll:GetChildren() do
			local claim = card:FindFirstChild("claim_button")
			if card:IsA("GuiObject") and claim and claim:IsA("GuiObject") and claim.Visible then
				if not first or card.LayoutOrder < first.LayoutOrder then
					first = card
				end
			end
		end
		if first then
			local offset = first.AbsolutePosition - scroll.AbsolutePosition + scroll.CanvasPosition
			local maxX = math.max(0, scroll.AbsoluteCanvasSize.X - scroll.AbsoluteWindowSize.X)
			local maxY = math.max(0, scroll.AbsoluteCanvasSize.Y - scroll.AbsoluteWindowSize.Y)
			scroll.CanvasPosition = Vector2.new(math.clamp(offset.X, 0, maxX), math.clamp(offset.Y, 0, maxY))
		end
	end)
end

function QuestController:Open()
	local frame = root
	if not frame then
		return
	end
	RequestQuests:Fire({})
	if frame.Visible then
		return
	end
	FunnelStep:Fire({ funnel = "Quest", step = "PanelOpened" })
	-- Opens on the board with a reward waiting, if the one last shown has none.
	if claimableCount(questsOf(selected)) == 0 then
		for _, spec in TABS do
			if claimableCount(questsOf(spec.board)) > 0 then
				selected = spec.board
				break
			end
		end
	end
	paint()
	frame.Visible = true
	UiMotion.StaggerChildren(list)
	scrollToClaimable()
end

function QuestController:Close()
	if root then
		root.Visible = false
	end
	confirming = nil
end

local function bindTabs(background: Instance)
	local track = background:FindFirstChild(SLIDER_NAME)
	for _, spec in TABS do
		local button: GuiButton? = child(track, spec.button, "GuiButton") or child(background, spec.button, "GuiButton")
		if not button then
			warn(`[QuestController] {GUI_NAME} is missing {spec.button}`)
			continue
		end
		local text = child(button, "quest_text", "TextLabel")
		setText(text, string.format(spec.text, 0, 0))
		local image = button :: any
		-- Its own UIScale also keeps UiMotion's hover grow off the tabs, as on the Settings tabs.
		local scale = button:FindFirstChildOfClass("UIScale")
		if not scale then
			scale = Instance.new("UIScale")
			scale.Name = "Tab"
			scale.Parent = button
		end
		table.insert(tabs, {
			board = spec.board,
			button = button,
			color = if button:IsA("ImageButton") then image.ImageColor3 else Color3.new(1, 1, 1),
			image = if button:IsA("ImageButton") then image.Image else "",
			scale = scale :: UIScale,
			text = text,
			label = spec.text,
		})
		janitor:Add(button.Activated:Connect(function()
			QuestController:SelectBoard(spec.board)
		end), "Disconnect")
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	local scroll = background and background:FindFirstChild("quests_scroll")
	local template = scroll and scroll:FindFirstChild("quest_container")
	if not frame or not frame:IsA("GuiObject") or not scroll or not scroll:IsA("ScrollingFrame") then
		warn(`[QuestController] {GUI_NAME}/{ROOT_NAME}/background/quests_scroll is missing`)
		return false
	end
	if not template or not template:IsA("GuiObject") then
		warn(`[QuestController] {GUI_NAME} has no quest_container to copy`)
		return false
	end
	frame.Visible = false
	root = frame
	list = scroll
	listHome = { position = scroll.Position, size = scroll.Size }
	rowTemplate = template:Clone()
	for _, row in scroll:GetChildren() do
		if row.Name == "quest_container" then
			row:Destroy()
		end
	end
	local coin = child(background, "coin", "GuiObject")
	if coin then
		coin.Visible = false
		coin.Parent = nil
		janitor:Add(coin, "Destroy")
		coinTemplate = coin
	end

	bindTabs(background)
	allLabel = child(background, "complete_all", "GuiObject")
	allButton = child(allLabel, "buy_button", "GuiButton")
	allText = allButton and child(allButton, "money_text", "TextLabel")
	allTitle = child(allLabel, "quests_text", "TextLabel")
	allSub = child(allLabel, "complete_sub", "TextLabel")
	allTitleText = if allTitle then allTitle.Text else ""
	allSubText = if allSub then allSub.Text else ""
	resetLabel = child(background, "daily_reset_text", "GuiObject")
	timeLabel = child(background, "time_text", "TextLabel")
	boardTitle = child(background, "board_title", "TextLabel")
	-- CHALLENGES leads to the Daily Challenges, on the Play menu's DAILY tab.
	local slider = background and background:FindFirstChild(SLIDER_NAME)
	local challenges: GuiButton? = child(slider, "challenges_button", "GuiButton")
		or child(background, "challenges_button", "GuiButton")
	if challenges then
		UiMotion.Button(challenges)
		janitor:Add(challenges.Activated:Connect(function()
			Sfx.Play("UI_Pop")
			local campaign = Loader.CampaignController
			if campaign then
				campaign:ShowDaily()
			end
		end), "Disconnect")
	end

	local button = allButton
	if button then
		janitor:Add(button.Activated:Connect(function()
			local board = currentBoard()
			local resetCost = resetPrice(board)
			if resetCost then
				if resetCost <= 0 or confirmed(`{selected}:reset`, allText, resetCost) then
					ResetDailyQuests:Fire({})
				end
				return
			end
			local cost = if board then tonumber(board.completeAllCost) or 0 else 0
			if cost <= 0 or confirmed(`{selected}:all`, allText, cost) then
				CompleteAllQuests:Fire({ board = selected })
			end
		end), "Disconnect")
	end
	local close: GuiButton? = child(background, "close", "GuiButton")
	if close then
		janitor:Add(close.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	return true
end

function QuestController:Init() end

function QuestController:Start()
	janitor:Add(QuestStatePacket.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.boards) ~= "table" then
			return
		end
		local previous = latest
		latest = data :: QuestState
		if self:IsOpen() then
			local claimedNow = newlyClaimed(previous, latest :: QuestState)
			for _, id in claimedNow do
				leaving[`{selected}:{id}`] = true
			end
			paint()
			if list and swappedSet(previous, latest :: QuestState) then
				UiMotion.StaggerChildren(list)
			end
			for _, id in claimedNow do
				local row = list and list:FindFirstChild(`quest_{id}`)
				if row and row:IsA("GuiObject") then
					UiMotion.Pop(row, 1.08)
					burstFrom(row)
				end
				local key = `{selected}:{id}`
				task.delay(LEAVE_SECONDS, function()
					leaving[key] = nil
					if self:IsOpen() then
						paint()
					end
				end)
			end
		end
		QuestController.Changed:Fire(latest)
	end), "Disconnect")
	PullRetry.Run(RequestQuests, function()
		return latest ~= nil
	end, "QuestController")

	if not bind() then
		return
	end
	LobbyPanels.Register(PANEL_NAME, {
		root = function()
			return root
		end,
		open = function()
			self:Open()
		end,
		close = function()
			self:Close()
		end,
		tabs = function(step: number)
			local ids, shown = {}, {}
			for _, tab in tabs do
				table.insert(ids, tab.board)
				shown[tab.board] = tab.button.Visible
			end
			self:SelectBoard(LobbyPanels.Step(ids, selected, step, function(board)
				return shown[board]
			end))
		end,
	})
	janitor:Add(task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			if self:IsOpen() then
				paintTimer()
			end
		end
	end), true)
end

return QuestController
