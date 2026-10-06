--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Signal = require(ReplicatedStorage.Packages.Signal)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local PullRetry = require(ReplicatedStorage.Shared.Util.PullRetry)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local QuestStatePacket = Packet("QuestState")
local RequestQuests = Packet("RequestQuests")
local ClaimQuest = Packet("ClaimQuest")
local SkipQuest = Packet("SkipQuest")
local CompleteAllQuests = Packet("CompleteAllQuests")

local PANEL_NAME = "Quests"
local GUI_NAME = "LobbyQuests"
local ROOT_NAME = "Quests"
local BAR_NAME = "ProgressBar/barbkg"
local MASK_EDGE = 0.496
local POP_SECONDS = 0.25
local CONFIRM_SECONDS = 3
local TICK_SECONDS = 1
local INACTIVE_TAB_TINT = 0.45
local TABS: { { board: string, button: string, text: string } } = {
	{ board = "Daily", button = "quest_button_1", text = "DAILY QUESTS" },
	{ board = "Beginner", button = "quest_button_2", text = "BEGINNER QUESTS" },
}

export type QuestRow = {
	id: string,
	text: string,
	progress: number,
	target: number,
	complete: boolean,
	claimed: boolean,
	locked: boolean,
	skipCost: number,
	rewards: { medals: number },
}

export type BoardState = {
	title: string,
	quests: { QuestRow },
	completeAllCost: number,
	resetsAt: number?,
}

export type QuestState = { boards: { Daily: BoardState?, Beginner: BoardState? } }

type Tab = { board: string, button: GuiButton, color: Color3 }

local QuestController = {}
QuestController.Changed = Signal.new()

local janitor = Janitor.new()
local rowJanitor = Janitor.new()
local root: GuiObject? = nil
local pop: UIScale? = nil
local list: ScrollingFrame? = nil
local rowTemplate: GuiObject? = nil
local tabs: { Tab } = {}
local allButton: GuiButton? = nil
local allText: TextLabel? = nil
local allLabel: GuiObject? = nil
local resetLabel: GuiObject? = nil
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

local function paintRow(quest: QuestRow, order: number)
	local template, parent = rowTemplate, list
	if not template or not parent then
		return
	end
	local frame = template:Clone()
	frame.Name = `quest_{quest.id}`
	frame.LayoutOrder = order
	rowJanitor:Add(frame, "Destroy")

	local target = math.max(1, quest.target)
	local progress = math.clamp(quest.progress, 0, target)
	setText(child(frame, "quest_title", "TextLabel"), quest.text)
	local bar = frame:FindFirstChild(BAR_NAME)
	local mask = barMask(bar)
	if mask then
		mask.Offset = Vector2.new(progress / target - MASK_EDGE, 0)
	end
	local fill = bar and bar:FindFirstChild("BarMoving")
	setText(fill and child(fill, "progress_text", "TextLabel"), `{Format.Comma(progress)}/{Format.Comma(target)}`)

	local go: GuiButton? = child(frame, "go_button", "GuiButton")
	if go then
		local goText = child(go, "button_text", "TextLabel")
		go.Visible = not quest.locked
		setText(goText, if quest.claimed then "DONE" elseif quest.complete then "CLAIM" else "GO")
		go.Active = not quest.claimed
		go.AutoButtonColor = not quest.claimed
		rowJanitor:Add(go.Activated:Connect(function()
			if quest.claimed then
				return
			elseif quest.complete then
				ClaimQuest:Fire({ board = selected, questId = quest.id })
			else
				LobbyPanels.Close(PANEL_NAME)
			end
		end), "Disconnect")
	end

	local buy: GuiButton? = child(frame, "buy_button", "GuiButton")
	if buy then
		local moneyText = child(buy, "money_text", "TextLabel")
		buy.Visible = not quest.complete and not quest.locked
		setText(moneyText, Format.Comma(quest.skipCost))
		local key = `{selected}:{quest.id}`
		rowJanitor:Add(buy.Activated:Connect(function()
			if confirmed(key, moneyText, quest.skipCost) then
				SkipQuest:Fire({ board = selected, questId = quest.id })
			end
		end), "Disconnect")
	end

	frame.Parent = parent
end

local function paintTimer()
	local board = currentBoard()
	local resetsAt = if board and type(board.resetsAt) == "number" then board.resetsAt else nil
	local shown = selected == "Daily" and resetsAt ~= nil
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

local function paint()
	rowJanitor:Cleanup()
	confirming = nil
	for _, tab in tabs do
		local active = tab.board == selected
		local button = tab.button :: any
		if button:IsA("ImageButton") then
			button.ImageColor3 = if active then tab.color else tab.color:Lerp(Color3.new(0, 0, 0), INACTIVE_TAB_TINT)
		end
	end

	local board = currentBoard()
	local quests = if board and type(board.quests) == "table" then board.quests else {}
	local order = 0
	for _, quest in quests do
		if type(quest) == "table" and type(quest.id) == "string" and type(quest.target) == "number" then
			order += 1
			paintRow(quest, order)
		end
	end

	local unclaimed = false
	for _, quest in quests do
		if type(quest) == "table" and not quest.claimed then
			unclaimed = true
		end
	end
	local cost = if board then tonumber(board.completeAllCost) or 0 else 0
	if allButton then
		allButton.Visible = unclaimed
	end
	if allLabel then
		allLabel.Visible = unclaimed
	end
	setText(allText, Format.Comma(cost))
	paintTimer()
end

function QuestController:GetState(): QuestState?
	return latest
end

-- A finished quest is waiting to be claimed on any board (the lobby HUD shows a dot on TASKS).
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
	selected = board
	if self:IsOpen() then
		paint()
	end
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
	paint()
	frame.Visible = true
	if pop then
		pop.Scale = 0.85
		UiTheme.Tween(pop, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	UiMotion.StaggerChildren(list)
end

function QuestController:Close()
	if root then
		root.Visible = false
	end
	confirming = nil
end

local function bindTabs(background: Instance)
	for _, spec in TABS do
		local button: GuiButton? = child(background, spec.button, "GuiButton")
		if not button then
			warn(`[QuestController] {GUI_NAME} is missing {spec.button}`)
			continue
		end
		setText(child(button, "quest_text", "TextLabel"), spec.text)
		local color = if button:IsA("ImageButton") then button.ImageColor3 else Color3.new(1, 1, 1)
		table.insert(tabs, { board = spec.board, button = button, color = color })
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
	rowTemplate = template:Clone()
	for _, row in scroll:GetChildren() do
		if row.Name == "quest_container" then
			row:Destroy()
		end
	end
	pop = UiTheme.New("UIScale", { Name = "Pop" }, frame)

	bindTabs(background)
	allButton = child(background, "buy_button", "GuiButton")
	allText = allButton and child(allButton, "money_text", "TextLabel")
	allLabel = child(background, "quests_text", "GuiObject")
	resetLabel = child(background, "daily_reset_text", "GuiObject")
	timeLabel = child(background, "time_text", "TextLabel")

	local button = allButton
	if button then
		janitor:Add(button.Activated:Connect(function()
			local board = currentBoard()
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
		latest = data :: QuestState
		if self:IsOpen() then
			paint()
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
