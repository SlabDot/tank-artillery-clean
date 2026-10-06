--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local WinStreakConfig = require(ReplicatedStorage.Shared.Config.WinStreakConfig)
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local WinStreakBoard = Packet("WinStreakBoard")
local RequestWinStreaks = Packet("RequestWinStreaks")

local PANEL_NAME = "WinStreaks"
local GUI_NAME = "LobbyWinStreaks"
local ROOT_NAME = "Win_Streaks"
local ROW_NAME = "player_frame"
-- Rows that land this soon after opening still cascade in.
local CASCADE_WINDOW = 1
local HEADSHOT = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"

local WinStreakController = {}

local janitor = Janitor.new()
local rowJanitor = Janitor.new()
local root: GuiObject? = nil
local list: ScrollingFrame? = nil
local rowTemplate: GuiObject? = nil
local latest: { [string]: any }? = nil
local openedAt = 0

local function setText(parent: Instance, name: string, text: string): TextLabel?
	local found = parent:FindFirstChild(name)
	if not found or not found:IsA("TextLabel") then
		return nil
	end
	found.Text = text
	return found
end

local function makeRow(entry: { [string]: any }, index: number)
	local template, parent = rowTemplate, list
	if not template or not parent then
		return
	end
	local userId = math.max(1, math.floor(tonumber(entry.userId) or 1))
	local rank = tonumber(entry.rank) or index
	local frame = template:Clone()
	frame.Name = `Row_{userId}`
	frame.LayoutOrder = rank
	frame.Visible = true

	local icon = frame:FindFirstChild("player_icon")
	if icon and icon:IsA("ImageLabel") then
		icon.Image = string.format(HEADSHOT, userId)
	end
	local rankIcon = frame:FindFirstChild("rank_icon")
	if rankIcon and rankIcon:IsA("GuiObject") then
		rankIcon.Visible = rank <= WinStreakConfig.PodiumSize
	end
	setText(frame, "rank_number", `#{rank}`)
	setText(frame, "streak_number", tostring(math.floor(tonumber(entry.streak) or 0)))
	local name = setText(frame, "player_name", tostring(entry.name or "Player"))
	if name and userId == Players.LocalPlayer.UserId then
		name.TextColor3 = UiTheme.Colors.Accent
	end

	rowJanitor:Add(frame, "Destroy")
	frame.Parent = parent
end

local function render()
	rowJanitor:Cleanup()
	local data = latest
	if not data or type(data.rows) ~= "table" then
		return
	end
	for index, entry in data.rows do
		if type(entry) == "table" and type(entry.userId) == "number" then
			makeRow(entry, index)
		end
	end
	if os.clock() - openedAt < CASCADE_WINDOW then
		UiMotion.StaggerChildren(list)
	end
end

local function open()
	local frame = root
	if not frame then
		return
	end
	frame.Visible = true
	openedAt = os.clock()
	UiMotion.StaggerChildren(list)
	RequestWinStreaks:Fire({})
end

local function close()
	if root then
		root.Visible = false
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	local scrolling = background and background:FindFirstChild("players_scrolling")
	if not frame or not frame:IsA("GuiObject") or not scrolling or not scrolling:IsA("ScrollingFrame") then
		warn(`[WinStreakController] {GUI_NAME}/{ROOT_NAME} is missing a part`)
		return false
	end
	local template = scrolling:FindFirstChild(ROW_NAME)
	if not template or not template:IsA("GuiObject") then
		warn(`[WinStreakController] {GUI_NAME} has no {ROW_NAME} row to copy`)
		return false
	end
	frame.Visible = false
	root = frame
	list = scrolling
	rowTemplate = template:Clone()
	for _, child in scrolling:GetChildren() do
		if child.Name == ROW_NAME then
			child:Destroy()
		end
	end
	local closeButton = background:FindFirstChild("close")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	return true
end

function WinStreakController:Init() end

function WinStreakController:Start()
	if not bind() then
		return
	end
	janitor:Add(rowJanitor, "Destroy")
	janitor:Add(WinStreakBoard.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.rows) ~= "table" then
			return
		end
		latest = data
		render()
	end), "Disconnect")

	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
	})
end

return WinStreakController
