--!strict
-- The match server's waiting room (the authored MatchWaiting screen): who is coming, who has joined, and the
-- countdown to the round; then, once the round is over, the cover while everyone is sent back to a lobby.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local UiMotion = require("../../Core/Ui/UiMotion")
local AvatarPortrait = require("../View/AvatarPortrait")

local MatchWaiting = Packet("MatchWaiting")

local GUI_NAME = "MatchWaiting"
local ROOT_NAME = "Waiting"
local SEAT_NAME = "seat"
local WAITING_TITLE = "WAITING FOR PLAYERS"
local LEAVING_TITLE = "BACK TO THE LOBBY..."
local READY_TEXT = "READY"
local JOINING_TEXT = "JOINING..."
local STARTING_TEXT = "GET READY!"
local TIMER_TEXT = "STARTING IN %d"
local READY_COLOR = Color3.fromRGB(120, 230, 110)
local JOINING_COLOR = Color3.fromRGB(190, 200, 225)
local MY_NAME_COLOR = Color3.fromRGB(255, 226, 120)
local JOINING_FADE = 0.45
local JOIN_POP = 1.12
-- In Studio nothing teleports, so the leaving cover lifts again after this long.
local STUDIO_LEAVE_SECONDS = 4

type Seat = { userId: number, name: string, level: number?, look: any?, team: number, joined: boolean }
type Ui = {
	root: GuiObject,
	title: TextLabel?,
	mode: TextLabel?,
	timer: TextLabel?,
	seats: GuiObject?,
	vs: GuiObject?,
	columns: { GuiObject },
	template: GuiObject,
}

local MatchWaitingController = {}

local log = Log.new("MatchWaitingController")

local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local ui: Ui? = nil
local phase = ""
local startsAt = 0
local cards: { [number]: GuiObject } = {}
local joined: { [number]: boolean } = {}
local shownKey = ""

local function text(parent: Instance?, name: string): TextLabel?
	local found = parent and parent:FindFirstChild(name, true)
	return if found and found:IsA("TextLabel") then found else nil
end

local function gui(parent: Instance?, name: string): GuiObject?
	local found = parent and parent:FindFirstChild(name, true)
	return if found and found:IsA("GuiObject") then found else nil
end

local function readSeats(data: any): { Seat }
	local list: { Seat } = {}
	for _, row in if type(data.seats) == "table" then data.seats else {} do
		if type(row) == "table" and type(row.userId) == "number" then
			table.insert(list, {
				userId = row.userId,
				name = if type(row.name) == "string" then row.name else "Player",
				level = if type(row.level) == "number" then row.level else nil,
				look = if type(row.look) == "table" then row.look else nil,
				team = if type(row.team) == "number" then row.team else 0,
				joined = row.joined == true,
			})
		end
	end
	return list
end

-- Team modes put each team in its own column; otherwise the seats alternate between the two.
local function columnOf(seat: Seat, index: number): number
	if seat.team == 1 or seat.team == 2 then
		return seat.team
	end
	return (index - 1) % 2 + 1
end

local function paintCard(card: GuiObject, seat: Seat)
	local mine = seat.userId == Players.LocalPlayer.UserId
	local name = text(card, "name_text")
	if name then
		name.Text = seat.name
		name.TextColor3 = if mine then MY_NAME_COLOR else Color3.new(1, 1, 1)
	end
	local status = text(card, "status_text")
	if status then
		status.Text = if seat.joined then READY_TEXT else JOINING_TEXT
		status.TextColor3 = if seat.joined then READY_COLOR else JOINING_COLOR
	end
	local badge = gui(card, "level_badge")
	if badge then
		badge.Visible = seat.level ~= nil
	end
	local level = text(card, "level_text")
	if level then
		level.Text = tostring(seat.level or 0)
	end
	local avatar = card:FindFirstChild("avatar", true)
	if avatar and avatar:IsA("ImageLabel") then
		AvatarPortrait.Fill(avatar, seat.userId, seat.look)
	end
	if card:IsA("ImageLabel") then
		card.ImageTransparency = if seat.joined then 0 else JOINING_FADE
	end
	if seat.joined and joined[seat.userId] == false then
		UiMotion.Pop(card, JOIN_POP)
	end
	joined[seat.userId] = seat.joined
end

local function paintSeats(view: Ui, seats: { Seat })
	local ids = {}
	for _, seat in seats do
		table.insert(ids, tostring(seat.userId))
	end
	local key = table.concat(ids, ",")
	if key ~= shownKey then
		shownKey = key
		cardJanitor:Cleanup()
		table.clear(cards)
		table.clear(joined)
		local counts = { 0, 0 }
		for index, seat in seats do
			local column = columnOf(seat, index)
			counts[column] += 1
			local card = view.template:Clone()
			card.LayoutOrder = counts[column]
			card.Parent = view.columns[column]
			cardJanitor:Add(card, "Destroy")
			cards[seat.userId] = card
		end
	end
	for _, seat in seats do
		local card = cards[seat.userId]
		if card then
			paintCard(card, seat)
		end
	end
end

local function paintTimer()
	local view = ui
	if not view or not view.timer then
		return
	end
	local timer = view.timer :: TextLabel
	timer.Visible = phase == "Waiting" or phase == "Starting"
	if phase == "Starting" then
		timer.Text = STARTING_TEXT
	else
		timer.Text = string.format(TIMER_TEXT, math.max(0, math.ceil(startsAt - Workspace:GetServerTimeNow())))
	end
end

local function show(visible: boolean)
	local view = ui
	if not view or view.root.Visible == visible then
		return
	end
	view.root.Visible = visible
	if visible then
		UiMotion.Open(view.root)
	end
end

local function apply(data: any)
	local view = ui
	if not view or type(data) ~= "table" or type(data.phase) ~= "string" then
		return
	end
	phase = data.phase
	startsAt = if type(data.startsAt) == "number" then data.startsAt else startsAt
	if phase == "Playing" then
		show(false)
		return
	end
	local leaving = phase == "Leaving"
	if view.title then
		view.title.Text = if leaving then LEAVING_TITLE else WAITING_TITLE
	end
	local mode = RoundConfig.Modes[data.mode]
	if view.mode then
		local roster = { players = if type(data.seats) == "table" then data.seats else {}, mode = data.mode }
		view.mode.Text = if mode then string.upper(RoundView.ModeLabel(roster, Players.LocalPlayer.UserId)) else ""
		view.mode.Visible = not leaving
	end
	for _, part in { view.seats, view.vs } do
		if part then
			part.Visible = not leaving
		end
	end
	if not leaving then
		paintSeats(view, readSeats(data))
	end
	paintTimer()
	show(true)
	if leaving and RunService:IsStudio() then
		task.delay(STUDIO_LEAVE_SECONDS, function()
			if phase == "Leaving" then
				show(false)
			end
		end)
	end
end

local function bind(): boolean
	local screen = ClientReady.WaitForGui(GUI_NAME)
	local root = screen and screen:FindFirstChild(ROOT_NAME)
	local seatsFrame = root and root:FindFirstChild("seats")
	local first = seatsFrame and seatsFrame:FindFirstChild("team_a")
	local second = seatsFrame and seatsFrame:FindFirstChild("team_b")
	local sample = first and first:FindFirstChild(SEAT_NAME)
	if not root or not root:IsA("GuiObject") or not first or not second or not sample or not sample:IsA("GuiObject") then
		log:WarnOnce(
			`{GUI_NAME}/{ROOT_NAME}/seats`,
			"%s/%s/seats/team_a, team_b or a sample %s is missing; the waiting room is not shown",
			GUI_NAME,
			ROOT_NAME,
			SEAT_NAME
		)
		return false
	end
	local template = sample:Clone()
	janitor:Add(template, "Destroy")
	for _, column in { first, second } do
		for _, item in column:GetChildren() do
			if item.Name == SEAT_NAME then
				item:Destroy()
			end
		end
	end
	root.Visible = false
	ui = {
		root = root,
		title = text(root, "title"),
		mode = text(root, "mode_text"),
		timer = text(root, "timer_text"),
		seats = gui(root, "seats"),
		vs = gui(root, "vs_text"),
		columns = { first :: GuiObject, second :: GuiObject },
		template = template,
	}
	return true
end

function MatchWaitingController:Init() end

function MatchWaitingController:Start()
	if not bind() then
		return
	end
	janitor:Add(cardJanitor, "Destroy")
	janitor:Add(MatchWaiting.OnClientEvent:Connect(apply), "Disconnect")
	janitor:Add(RunService.Heartbeat:Connect(function()
		local view = ui
		if view and view.root.Visible then
			paintTimer()
		end
	end), "Disconnect")
end

return MatchWaitingController
