--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))

local RoundState = Packet("RoundState")
local ClaimQuest = Packet("ClaimQuest")
local StartPractice = Packet("StartPractice")

local GUI_NAME = "LobbyHud"
local ROOT_NAME = "HUD_2"
local TASK_ROWS = { "second_task", "third_task", "fourth_task" }
-- The authored task bar has its frame baked in, so the unfilled part is dimmed rather than hidden.
local TASK_BAR_MASK = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.494, 0),
	NumberSequenceKeypoint.new(0.498, 0.7),
	NumberSequenceKeypoint.new(1, 0.7),
})
local MASK_EDGE = 0.496
local LOCKED_TEXT = 0.5
local COUNTER_ROLL_SECONDS = 0.6

type TaskRow = {
	root: GuiObject,
	info: TextLabel?,
	bar: UIGradient?,
	check: GuiObject?,
	go: GuiButton?,
	quest: { [string]: any }?,
	board: string?,
}

local LobbyHudController = {}

local janitor = Janitor.new()
local root: GuiObject? = nil
local taskHeader: TextLabel? = nil
local taskRows: { TaskRow } = {}

local function child(parent: Instance?, name: string): any
	return parent and parent:FindFirstChild(name)
end

local function lobby(): any
	return Loader.LobbyController
end

local function openDesigned(name: string)
	local controller = lobby()
	if controller then
		controller:OpenDesigned(name)
	end
end

local function connect(button: Instance?, callback: () -> ())
	if button and button:IsA("GuiButton") then
		janitor:Add(button.Activated:Connect(callback), "Disconnect")
	end
end

local function bindMenu(container: Instance?)
	local actions: { [string]: () -> () } = {
		WEAPONS = function()
			openDesigned("Weapons")
		end,
		TASKS = function()
			openDesigned("Quests")
		end,
		SHOP = function()
			local controller = lobby()
			if controller then
				controller:OpenPanel("Shop")
			end
		end,
		SETTINGS = function()
			openDesigned("Settings")
		end,
	}
	local frame = child(container, "Frame")
	if not frame then
		return
	end
	for _, button in frame:GetChildren() do
		local label = if button:IsA("GuiButton") then button:FindFirstChildOfClass("TextLabel") else nil
		local action = if label then actions[string.upper(label.Text)] else nil
		if action then
			connect(button, action)
		end
	end
end

local function bindMedals(container: Instance?, data: Instance)
	local label = child(child(container, "number_background"), "number_text")
	local medals = data:WaitForChild("Medals", 10)
	if label and medals and medals:IsA("NumberValue") then
		local shown = janitor:Add(Instance.new("NumberValue"), "Destroy") :: NumberValue
		janitor:Add(shown.Changed:Connect(function(value: number)
			label.Text = Format.Comma(math.floor(value + 0.5))
		end), "Disconnect")
		shown.Value = medals.Value
		label.Text = Format.Comma(medals.Value)
		janitor:Add(medals.Changed:Connect(function(value: number)
			UiTheme.Tween(shown, COUNTER_ROLL_SECONDS, { Value = value })
		end), "Disconnect")
	end
	connect(child(container, "add_button"), function()
		local controller = lobby()
		if controller then
			controller:OpenPanel("Shop")
		end
	end)
end

local function nextRewardLevel(level: number): number?
	local best: number? = nil
	for rewardLevel in RewardsConfig.LevelRewards do
		if rewardLevel > level and (best == nil or rewardLevel < best) then
			best = rewardLevel
		end
	end
	return best
end

local function bindLevel(container: Instance?, data: Instance)
	local label = child(child(container, "level_background"), "level_text")
	local xp = data:WaitForChild("Xp", 10)
	if not label or not xp or not xp:IsA("NumberValue") then
		return
	end
	local function paint()
		local level = PlayerLevel.FromXp(xp.Value)
		local rewardAt = nextRewardLevel(level)
		label.Text = if rewardAt then `Lvl {rewardAt} Reward` else `Level {level}`
	end
	janitor:Add(xp.Changed:Connect(paint), "Disconnect")
	paint()
end

local function bindRow(row: Instance?): TaskRow?
	if not row or not row:IsA("GuiObject") then
		return nil
	end
	local barImage = child(row, "task_bar")
	local bar: UIGradient? = nil
	if barImage then
		bar = barImage:FindFirstChildOfClass("UIGradient")
		if not bar then
			bar = UiTheme.New("UIGradient", { Transparency = TASK_BAR_MASK }, barImage)
		end
	end
	local entry: TaskRow = {
		root = row,
		info = child(row, "task_info"),
		bar = bar,
		check = child(row, "check_icon"),
		go = child(row, "go_button"),
		quest = nil,
		board = nil,
	}
	local hit: TextButton = UiTheme.New("TextButton", {
		Name = "OpenTasks",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = row.ZIndex + 1,
	}, row)
	connect(hit, function()
		openDesigned("Quests")
	end)
	if entry.go then
		entry.go.ZIndex = row.ZIndex + 2
		connect(entry.go, function()
			local quest = entry.quest
			if quest and quest.complete and not quest.claimed then
				ClaimQuest:Fire({ board = entry.board, questId = quest.id })
			end
		end)
	end
	return entry
end

local function pickBoard(state: any): (string?, any)
	local boards = if type(state) == "table" then state.boards else nil
	if type(boards) ~= "table" then
		return nil, nil
	end
	local beginner = boards.Beginner
	if type(beginner) == "table" and type(beginner.quests) == "table" then
		for _, quest in beginner.quests do
			if not quest.claimed then
				return "Beginner", beginner
			end
		end
	end
	return if type(boards.Daily) == "table" then "Daily" else nil, boards.Daily
end

local function paintTasks(state: any)
	local boardName, board = pickBoard(state)
	local quests = if board and type(board.quests) == "table" then board.quests else {}
	local open, claimed = {}, 0
	for _, quest in quests do
		if quest.claimed then
			claimed += 1
		else
			table.insert(open, quest)
		end
	end
	if taskHeader then
		taskHeader.Text = if boardName then `{string.upper(boardName)} TASK [{claimed}/{#quests}]` else "TASKS"
	end
	for index, row in taskRows do
		local quest = open[index]
		row.quest, row.board = quest, boardName
		row.root.Visible = quest ~= nil
		if not quest then
			continue
		end
		local target = math.max(1, tonumber(quest.target) or 1)
		local progress = math.clamp(tonumber(quest.progress) or 0, 0, target)
		if row.info then
			row.info.Text = string.upper(tostring(quest.text))
			row.info.TextTransparency = if quest.locked then LOCKED_TEXT else 0
		end
		if row.bar then
			row.bar.Offset = Vector2.new(progress / target - MASK_EDGE, 0)
		end
		if row.check then
			row.check.Visible = quest.complete == true
		end
		if row.go then
			row.go.Visible = quest.complete == true and not quest.claimed
		end
	end
end

local function bindTasks(container: Instance?)
	local frame = child(container, "tasks_frame")
	if not frame then
		return
	end
	taskHeader = child(child(frame, "first_task"), "task_info")
	for _, name in TASK_ROWS do
		local row = bindRow(child(frame, name))
		if row then
			table.insert(taskRows, row)
		end
	end
	local quests = Loader.QuestController
	if quests then
		janitor:Add(quests.Changed:Connect(paintTasks), "Disconnect")
		paintTasks(quests:GetState())
	end
end

local function bindPractice(container: Instance?)
	local frame = child(container, "buttons_frame")
	connect(child(frame, "training_button"), function()
		StartPractice:Fire({ kind = "Solo" })
	end)
	connect(child(frame, "practice_button"), function()
		StartPractice:Fire({ kind = "Bot" })
	end)
end

function LobbyHudController:Init() end

function LobbyHudController:Start()
	local player = Players.LocalPlayer
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = child(gui, ROOT_NAME)
	if not frame then
		warn(`[LobbyHudController] {GUI_NAME}/{ROOT_NAME} is missing`)
		return
	end
	frame.Visible = true
	root = frame
	for name, away in {
		Container_Up = UDim2.fromScale(0, -0.5),
		Container_Bottom = UDim2.fromScale(0, 0.5),
		Button_Container = UDim2.fromScale(0, 0.5),
		Container_Left = UDim2.fromScale(-0.5, 0),
		Container_Right = UDim2.fromScale(0.5, 0),
	} do
		local part = child(frame, name)
		if part and part:IsA("GuiObject") then
			UiFocus.RegisterHud(part, away)
		end
	end

	bindMenu(child(frame, "Container_Bottom"))
	connect(child(child(child(frame, "Button_Container"), "button_background"), "play_button"), function()
		local queue = Loader.QueueController
		if queue then
			queue:OpenModes()
		end
	end)
	bindPractice(child(frame, "Container_Left"))
	bindTasks(child(frame, "Container_Left"))

	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or not root then
			return
		end
		local inMatch = data.phase ~= "Lobby" and RoundView.InMatch(data, player.UserId)
		root.Visible = not inMatch
	end), "Disconnect")

	ClientReady.BindPlayerData(function(data: Folder)
		bindMedals(child(frame, "Container_Up"), data)
		bindLevel(child(frame, "Container_Right"), data)
	end)
end

return LobbyHudController
