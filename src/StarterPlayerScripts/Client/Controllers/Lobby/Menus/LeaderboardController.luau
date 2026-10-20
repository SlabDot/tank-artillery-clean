--!strict
local Players = game:GetService("Players")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local WinStreakConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/WinStreakConfig")
local LobbyPanels = require("../LobbyPanels")
local UiMotion = require("../../Core/Ui/UiMotion")

local WinStreakBoard = Packet("WinStreakBoard")
local RequestWinStreaks = Packet("RequestWinStreaks")
local LeaderboardSnapshot = Packet("LeaderboardSnapshot")
local RequestLeaderboard = Packet("RequestLeaderboard")

local PANEL_NAME = "Leaderboards"
local GUI_NAME = "LobbyWinStreaks"
local ROOT_NAME = "Win_Streaks"
local ROW_NAME = "player_frame"
local STREAK_BOARD = "WinStreak"
-- Rows that land this soon after a tab opens still cascade in.
local CASCADE_WINDOW = 1
local HEADSHOT = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"
local OUTSIDE_TOP = "-"
local LOADING_TEXT = "LOADING..."
-- players_scrolling's height while your pinned row shows under it; otherwise it runs to the panel's bottom.
local SHORT_SIZE_ATTRIBUTE = "ShortSize"

type Entry = { rank: number, userId: number, name: string, value: number }
type Board = { rows: { Entry }, mine: number, myRank: number? }
type Tab = { button: GuiButton, board: string, icon: string, label: string, outline: UIStroke? }

local LeaderboardController = {}

local log = Log.new("LeaderboardController")

local janitor = Janitor.new()
local rowJanitor = Janitor.new()
-- Rows are reused by position rather than rebuilt, so avatars that are already loaded never blink out.
local rowPool: { GuiObject } = {}
local emptyMessage = ""
local root: GuiObject? = nil
local list: ScrollingFrame? = nil
local listSizes: { full: UDim2, short: UDim2 }? = nil
local rowTemplate: GuiObject? = nil
local myRow: GuiObject? = nil
local valueHeader: TextLabel? = nil
local emptyText: GuiObject? = nil
local tabs: { Tab } = {}
local boards: { [string]: Board } = {}
local current = STREAK_BOARD
local openedAt = 0
local cascaded = false

local function setText(parent: Instance, name: string, text: string): TextLabel?
	local found = parent:FindFirstChild(name)
	if not found or not found:IsA("TextLabel") then
		return nil
	end
	found.Text = text
	return found
end

local function currentTab(): Tab?
	for _, tab in tabs do
		if tab.board == current then
			return tab
		end
	end
	return nil
end

-- Ranks 1 to 3 wear the badge art the authored rows carried (kept as Rank1..Rank3 attributes on rank_icon).
local function paintRow(frame: Instance, entry: Entry, icon: string)
	local slot = frame:FindFirstChild("player_icon")
	local picture = slot and slot:FindFirstChild("headshot") or slot
	if picture and picture:IsA("ImageLabel") then
		picture.Image = string.format(HEADSHOT, math.max(1, entry.userId))
	end
	local badge = frame:FindFirstChild("rank_icon")
	local art = badge and badge:GetAttribute(`Rank{entry.rank}`)
	if badge and badge:IsA("ImageLabel") then
		badge.Visible = entry.rank > 0 and entry.rank <= WinStreakConfig.PodiumSize and type(art) == "string"
		if type(art) == "string" then
			badge.Image = art
		end
	end
	setText(frame, "rank_number", if entry.rank > 0 then tostring(entry.rank) else OUTSIDE_TOP)
	setText(frame, "value_number", Format.Short(entry.value))
	local valueIcon = frame:FindFirstChild("value_icon")
	if valueIcon and valueIcon:IsA("ImageLabel") and icon ~= "" then
		valueIcon.Image = icon
	end
	setText(frame, "player_name", string.upper(entry.name))
end

local function rowAt(index: number): GuiObject?
	local existing = rowPool[index]
	if existing then
		return existing
	end
	local template, parent = rowTemplate, list
	if not template or not parent then
		return nil
	end
	local frame = template:Clone()
	frame.Name = `Row_{index}`
	frame.LayoutOrder = index
	rowJanitor:Add(frame, "Destroy")
	frame.Parent = parent
	rowPool[index] = frame
	return frame
end

local function render(cascade: boolean)
	local tab = currentTab()
	local board = boards[current]
	local template, parent = rowTemplate, list
	if valueHeader and tab then
		valueHeader.Text = tab.label
	end
	for _, other in tabs do
		if other.outline then
			other.outline.Enabled = other.board == current
		end
	end
	if emptyText then
		emptyText.Visible = board == nil or #board.rows == 0
		if emptyText:IsA("TextLabel") then
			emptyText.Text = if board then emptyMessage else LOADING_TEXT
		end
	end
	local icon = if tab then tab.icon else ""
	local me = Players.LocalPlayer
	-- Your pinned row only shows while you are outside the listed top; inside it you are already on the list.
	if myRow then
		myRow.Visible = not (board and board.myRank)
		if parent and listSizes then
			parent.Size = if myRow.Visible then listSizes.short else listSizes.full
		end
		paintRow(myRow, {
			rank = if board then board.myRank or 0 else 0,
			userId = me.UserId,
			name = me.DisplayName,
			value = if board then board.mine else 0,
		}, icon)
	end
	local rows = if board then board.rows else {}
	for index, entry in rows do
		local frame = rowAt(index)
		if frame then
			frame.Visible = true
			paintRow(frame, entry, icon)
		end
	end
	for index = #rows + 1, #rowPool do
		rowPool[index].Visible = false
	end
	if cascade and not cascaded and #rows > 0 and template and parent then
		cascaded = true
		UiMotion.StaggerChildren(parent)
	end
end

local function readRows(rows: any, valueKey: string): { Entry }
	local entries: { Entry } = {}
	if type(rows) ~= "table" then
		return entries
	end
	for index, row in rows do
		if type(row) == "table" and type(row.userId) == "number" then
			table.insert(entries, {
				rank = if type(row.rank) == "number" then row.rank else index,
				userId = row.userId,
				name = tostring(row.name or "Player"),
				value = math.floor(tonumber(row[valueKey]) or 0),
			})
		end
	end
	return entries
end

-- Every tab is fetched together when the panel opens, so switching tabs shows data that is already here.
local function requestAll()
	RequestWinStreaks:Fire({})
	local categories = {}
	for _, tab in tabs do
		if tab.board ~= STREAK_BOARD then
			table.insert(categories, tab.board)
		end
	end
	RequestLeaderboard:Fire({ categories = categories })
end

local function selectBoard(board: string)
	current = board
	render(false)
end

local function open()
	local frame = root
	if not frame then
		return
	end
	frame.Visible = true
	openedAt = os.clock()
	cascaded = false
	render(true)
	requestAll()
end

local function close()
	if root then
		root.Visible = false
	end
end

local function bindTabs(background: Instance)
	local holder = background:FindFirstChild("tabs")
	if not holder then
		log:WarnOnce("tabs", "%s/%s/background/tabs is missing; only win streaks show", GUI_NAME, ROOT_NAME)
		return
	end
	for _, button in holder:GetChildren() do
		local board, icon = button:GetAttribute("Board"), button:GetAttribute("Icon")
		if button:IsA("GuiButton") and type(board) == "string" then
			local text = button:FindFirstChildWhichIsA("TextLabel")
			local outline = button:FindFirstChild("ActiveOutline")
			table.insert(tabs, {
				button = button,
				board = board,
				icon = if type(icon) == "string" then icon else "",
				label = if text then text.Text else board,
				outline = if outline and outline:IsA("UIStroke") then outline else nil,
			})
			janitor:Add(button.Activated:Connect(function()
				if current ~= board then
					selectBoard(board)
				end
			end), "Disconnect")
		end
	end
	table.sort(tabs, function(a, b)
		return a.button.LayoutOrder < b.button.LayoutOrder
	end)
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	local scrolling = background and background:FindFirstChild("players_scrolling")
	if not frame or not frame:IsA("GuiObject") or not scrolling or not scrolling:IsA("ScrollingFrame") then
		log:WarnOnce(
			ROOT_NAME,
			"%s/%s/background/players_scrolling is missing; the leaderboard panel is not bound",
			GUI_NAME,
			ROOT_NAME
		)
		return false
	end
	local template = scrolling:FindFirstChild(ROW_NAME)
	if not template or not template:IsA("GuiObject") then
		log:WarnOnce(
			ROW_NAME,
			"%s/%s/background/players_scrolling has no %s row to copy; the leaderboard panel is not bound",
			GUI_NAME,
			ROOT_NAME,
			ROW_NAME
		)
		return false
	end
	frame.Visible = false
	root = frame
	list = scrolling
	local short = scrolling:GetAttribute(SHORT_SIZE_ATTRIBUTE)
	listSizes = { full = scrolling.Size, short = if typeof(short) == "UDim2" then short else scrolling.Size }
	-- AutomaticCanvasSize never grew for rows sized by an aspect ratio, so the list could not scroll: the canvas
	-- follows the layout's content instead.
	local layout = scrolling:FindFirstChildOfClass("UIListLayout")
	if layout then
		scrolling.AutomaticCanvasSize = Enum.AutomaticSize.None
		local function fit()
			scrolling.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y)
		end
		janitor:Add(layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit), "Disconnect")
		fit()
	end
	rowTemplate = template:Clone()
	for _, child in scrolling:GetChildren() do
		if child.Name == ROW_NAME then
			child:Destroy()
		end
	end
	local mine = background:FindFirstChild("my_row")
	myRow = if mine and mine:IsA("GuiObject") then mine else nil
	local header = background:FindFirstChild("value_text")
	valueHeader = if header and header:IsA("TextLabel") then header else nil
	local empty = background:FindFirstChild("empty_text")
	emptyText = if empty and empty:IsA("GuiObject") then empty else nil
	if empty and empty:IsA("TextLabel") then
		emptyMessage = empty.Text
		empty.Visible = false
	end
	local closeButton = background:FindFirstChild("close")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	bindTabs(background)
	return true
end

function LeaderboardController:Init() end

function LeaderboardController:Start()
	if not bind() then
		return
	end
	janitor:Add(rowJanitor, "Destroy")
	janitor:Add(WinStreakBoard.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.rows) ~= "table" then
			return
		end
		local rows = readRows(data.rows, "streak")
		local myRank = nil
		for _, entry in rows do
			if entry.userId == Players.LocalPlayer.UserId then
				myRank = entry.rank
			end
		end
		boards[STREAK_BOARD] = { rows = rows, mine = math.floor(tonumber(data.best) or 0), myRank = myRank }
		if current == STREAK_BOARD then
			render(os.clock() - openedAt < CASCADE_WINDOW)
		end
	end), "Disconnect")
	janitor:Add(LeaderboardSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.category) ~= "string" then
			return
		end
		local me = if type(data.me) == "table" then data.me else {}
		boards[data.category] = {
			rows = readRows(data.rows, "value"),
			mine = math.floor(tonumber(me.value) or 0),
			myRank = if type(me.rank) == "number" then me.rank else nil,
		}
		if current == data.category then
			render(os.clock() - openedAt < CASCADE_WINDOW)
		end
	end), "Disconnect")

	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
		tabs = function(step: number)
			local ids = {}
			for _, tab in tabs do
				table.insert(ids, tab.board)
			end
			local board = LobbyPanels.Step(ids, current, step)
			if board ~= current then
				selectBoard(board)
			end
		end,
	})
end

return LeaderboardController
