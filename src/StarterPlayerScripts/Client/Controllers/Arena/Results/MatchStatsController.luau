--!strict
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local AvatarPortrait = require("../View/AvatarPortrait")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local UiFocus = require("../../Core/Ui/UiFocus")
local UiMotion = require("../../Core/Ui/UiMotion")

local MatchStats = Packet("MatchStats")
local RequestMatchStats = Packet("RequestMatchStats")
local RoundState = Packet("RoundState")

local GUI_NAME = "MatchScoreboard"
local ROOT_NAME = "Match_Stats"
-- Not Tab: Roblox keeps Tab permanently bound to its own player list.
local TOGGLE_KEY = Enum.KeyCode.M
local POP_SECONDS = 0.25

type Row = {
	root: GuiObject,
	icon: ImageLabel?,
	name: TextLabel?,
	damage: TextLabel?,
	eda: TextLabel?,
	ping: TextLabel?,
	nameColor: Color3,
}

local MatchStatsController = {}

local log = Log.new("MatchStatsController")

local janitor = Janitor.new()
local root: GuiObject? = nil
local pop: UIScale? = nil
local list: ScrollingFrame? = nil
local modeLabel: TextLabel? = nil
local rowTemplate: GuiObject? = nil
local rows: { [number]: Row } = {}
local latest: { [string]: any }? = nil
local matchLabel: string? = nil
local inMatch = false
local closing = false

local function label(parent: Instance, name: string): TextLabel?
	local found = parent:FindFirstChild(name)
	return if found and found:IsA("TextLabel") then found else nil
end

local function makeRow(userId: number): Row?
	local template, parent = rowTemplate, list
	if not template or not parent then
		return nil
	end
	local frame = template:Clone()
	frame.Name = `Row_{userId}`
	local icon = frame:FindFirstChild("player_icon")
	local name = label(frame, "player_name")
	local row: Row = {
		root = frame,
		icon = if icon and icon:IsA("ImageLabel") then icon else nil,
		name = name,
		damage = label(frame, "player_dmg_text"),
		eda = label(frame, "player_eda_text"),
		ping = label(frame, "player_ping_text"),
		nameColor = if name then name.TextColor3 else Color3.new(1, 1, 1),
	}
	frame.Parent = parent
	return row
end

local function sorted(data: { [string]: any }): { { [string]: any } }
	local entries = {}
	if type(data.rows) == "table" then
		for _, entry in data.rows do
			if type(entry) == "table" and type(entry.userId) == "number" then
				table.insert(entries, entry)
			end
		end
	end
	table.sort(entries, function(a, b)
		local damageA, damageB = tonumber(a.damage) or 0, tonumber(b.damage) or 0
		if damageA ~= damageB then
			return damageA > damageB
		end
		return (tonumber(a.kills) or 0) > (tonumber(b.kills) or 0)
	end)
	return entries
end

local function paint()
	local data = latest
	if not data then
		return
	end
	if modeLabel then
		local mode = RoundConfig.Modes[data.mode]
		modeLabel.Text = string.upper(matchLabel or if mode then mode.name else "Free for all")
	end
	local seen: { [number]: boolean } = {}
	for rank, entry in sorted(data) do
		local userId = entry.userId
		seen[userId] = true
		local row = rows[userId] or makeRow(userId)
		if not row then
			continue
		end
		rows[userId] = row
		row.root.LayoutOrder = rank
		if row.icon then
			AvatarPortrait.Fill(row.icon, userId, entry.look)
		end
		if row.name then
			row.name.Text = tostring(entry.name or "Player")
			row.name.TextColor3 = if userId == Players.LocalPlayer.UserId then UiTheme.Colors.Accent else row.nameColor
		end
		if row.damage then
			row.damage.Text = Format.Comma(tonumber(entry.damage) or 0)
		end
		if row.eda then
			row.eda.Text = `{tonumber(entry.kills) or 0}   {tonumber(entry.deaths) or 0}   {tonumber(entry.assists) or 0}`
		end
		if row.ping then
			row.ping.Text = `{tonumber(entry.ping) or 0} ms`
		end
	end
	for userId, row in rows do
		if not seen[userId] then
			row.root:Destroy()
			rows[userId] = nil
		end
	end
end

function MatchStatsController:IsOpen(): boolean
	return root ~= nil and root.Visible
end

function MatchStatsController:Close()
	local frame = root
	if frame and frame.Visible and not closing then
		closing = true
		UiFocus.Unfocus("MatchStats")
		UiMotion.Close(frame, function()
			closing = false
			frame.Visible = false
		end)
	end
end

function MatchStatsController:Open()
	local frame = root
	if not frame or not inMatch or (frame.Visible and not closing) then
		return
	end
	closing = false
	paint()
	frame.Visible = true
	UiMotion.StaggerChildren(list)
	UiFocus.Focus("MatchStats", function()
		MatchStatsController:Close()
	end)
	if pop then
		pop.Scale = 0.85
		UiTheme.Tween(pop, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	RequestMatchStats:Fire({})
end

function MatchStatsController:Toggle()
	if self:IsOpen() and not closing then
		self:Close()
	else
		self:Open()
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	local scrolling = background and background:FindFirstChild("players_scrolling")
	local template = scrolling and scrolling:FindFirstChild("player_container")
	if not frame or not frame:IsA("GuiObject") or not scrolling or not scrolling:IsA("ScrollingFrame") then
		log:WarnOnce(
			"players_scrolling",
			"%s/%s/background/players_scrolling (ScrollingFrame) is missing; match stats are not shown",
			GUI_NAME,
			ROOT_NAME
		)
		return false
	end
	if not template or not template:IsA("GuiObject") then
		log:WarnOnce(
			"player_container",
			"%s/%s/background/players_scrolling/player_container row template is missing; match stats are not shown",
			GUI_NAME,
			ROOT_NAME
		)
		return false
	end
	frame.Visible = false
	root = frame
	list = scrolling
	rowTemplate = template:Clone()
	for _, child in scrolling:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	pop = UiTheme.New("UIScale", { Name = "Pop" }, frame)
	local mode = background:FindFirstChild("mode_frame")
	modeLabel = if mode then label(mode, "info_text") else nil
	local close = background:FindFirstChild("close")
	if close and close:IsA("GuiButton") then
		UiMotion.Button(close)
		janitor:Add(close.Activated:Connect(function()
			MatchStatsController:Close()
		end), "Disconnect")
	end
	return true
end

function MatchStatsController:Init() end

function MatchStatsController:Start()
	if not bind() then
		return
	end
	janitor:Add(MatchStats.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		latest = data
		if self:IsOpen() then
			paint()
		end
	end), "Disconnect")

	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		inMatch = data.phase ~= "Lobby" and RoundView.InMatch(data, Players.LocalPlayer.UserId)
		matchLabel = if inMatch then RoundView.ModeLabel(data, Players.LocalPlayer.UserId) else nil
		if not inMatch then
			self:Close()
		end
	end), "Disconnect")

	janitor:Add(UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == TOGGLE_KEY then
			self:Toggle()
		end
	end), "Disconnect")
end

return MatchStatsController
