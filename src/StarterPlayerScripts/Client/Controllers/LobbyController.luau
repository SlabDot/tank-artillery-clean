--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local Wallet = require(ReplicatedStorage.Shared.Util.Wallet)

local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")
local JoinQueue = Packet("JoinQueue")
local LeaveQueue = Packet("LeaveQueue")
local RoundState = Packet("RoundState")
local RequestRoundState = Packet("RequestRoundState")

local Colors = UiTheme.Colors

local MODES = {
	{ id = "FFA", label = "Free-for-all" },
	{ id = "Teams", label = "2v2 Teams" },
}
local STATUS_REPAINT_SECONDS = 0.25
local CURRENCY_ROLL_SECONDS = 0.6
local MENU_BUTTON_SIZE = UDim2.fromOffset(120, 50)
local IN_MATCH_PHASES = { Countdown = true, Active = true, Ending = true }

export type PanelSpec = {
	id: string,
	title: string,
	icon: string,
	order: number,
	size: Vector2?,
	build: (body: Frame) -> (),
	onOpen: (() -> ())?,
}

type Panel = { spec: PanelSpec, window: UiTheme.Window }

local LobbyController = {}

local janitor = Janitor.new()
local root: Frame? = nil
local menu: Frame? = nil
local playButton: TextButton? = nil
local statusLabel: TextLabel? = nil
local subLabel: TextLabel? = nil
local currencyLabel: TextLabel? = nil
local modeButtons: { [string]: TextButton } = {}
local panels: { [string]: Panel } = {}
local pendingSpecs: { PanelSpec } = {}
local openPanelId: string? = nil
local selectedMode = "FFA"
local queue = {
	inQueue = false,
	open = true,
	size = 0,
	max = 4,
	needed = 2,
	mode = "FFA",
	sizes = { FFA = 0, Teams = 0 } :: { [string]: number },
	deadline = nil :: number?,
}
local inMatch = false

local function modeLabel(id: string): string
	for _, mode in MODES do
		if mode.id == id then
			return mode.label
		end
	end
	return id
end

function LobbyController:GetMode(): string
	return selectedMode
end

function LobbyController:IsInMatch(): boolean
	return inMatch
end

function LobbyController:ClosePanel()
	local id = openPanelId
	openPanelId = nil
	local panel = if id then panels[id] else nil
	if panel then
		panel.window.backdrop.Visible = false
	end
end

function LobbyController:OpenPanel(id: string)
	local panel = panels[id]
	if not panel or inMatch then
		return
	end
	self:ClosePanel()
	openPanelId = id
	panel.window.backdrop.Visible = true
	if panel.spec.onOpen then
		panel.spec.onOpen()
	end
end

local function paintModes()
	local locked = queue.inQueue
	local shown = if locked then queue.mode else selectedMode
	for id, button in modeButtons do
		local active = id == shown
		UiTheme.SetButton(button, modeLabel(id), if active then Colors.Accent else Colors.Neutral, not locked)
		button.TextColor3 = if active then Colors.Ink else Colors.Text
	end
end

local function paintQueue()
	local play, status, sub = playButton, statusLabel, subLabel
	if not play or not status or not sub then
		return
	end
	paintModes()

	if not queue.open then
		UiTheme.SetButton(play, "ROUND IN PROGRESS", Colors.Neutral, false)
		status.Text = "The queue opens when the round ends"
		sub.Text = ""
		return
	end

	local counts = `{queue.sizes.FFA or 0} in Free-for-all   ·   {queue.sizes.Teams or 0} in 2v2`
	if not queue.inQueue then
		UiTheme.SetButton(play, "PLAY", Colors.Good, true)
		status.Text = `Ready to battle: {modeLabel(selectedMode)}`
		sub.Text = counts
		return
	end

	UiTheme.SetButton(play, "LEAVE QUEUE", Colors.Bad, true)
	local deadline = queue.deadline
	if deadline then
		status.Text = `Starting in {math.max(0, math.ceil(deadline - os.clock()))}s`
	else
		status.Text = if RoundConfig.Party.AllowSolo
			then "Starting solo practice..."
			else `Waiting for players (need {queue.needed})`
	end
	sub.Text = `{modeLabel(queue.mode)}   ·   {queue.size}/{queue.max} queued`
end

local function onPlay()
	if queue.inQueue then
		LeaveQueue:Fire({})
		return
	end
	if not queue.open then
		return
	end
	JoinQueue:Fire({ mode = selectedMode })
end

local function addPanel(spec: PanelSpec)
	local host, column = root, menu
	if not host or not column or panels[spec.id] then
		return
	end
	local window = UiTheme.Window(host, spec.title, spec.size or Vector2.new(560, 420), function()
		LobbyController:ClosePanel()
	end)
	janitor:Add(window.backdrop, "Destroy")
	panels[spec.id] = { spec = spec, window = window }
	spec.build(window.body)

	UiTheme.Button(column, {
		name = spec.id,
		text = `{spec.icon} {spec.title}`,
		color = Colors.PanelLight,
		size = MENU_BUTTON_SIZE,
		textSize = 17,
		layoutOrder = spec.order,
		onClick = function()
			if openPanelId == spec.id then
				LobbyController:ClosePanel()
			else
				LobbyController:OpenPanel(spec.id)
			end
		end,
	})
end

function LobbyController:RegisterPanel(spec: PanelSpec)
	if root then
		addPanel(spec)
		return
	end
	table.insert(pendingSpecs, spec)
end

local function buildCurrency(host: Frame)
	local pill = UiTheme.Card(host, UDim2.fromOffset(190, 42), UDim2.fromOffset(12, 10), "Currency")
	UiTheme.BindScale(pill)
	UiTheme.Label(pill, {
		text = "🪙",
		size = UDim2.fromOffset(40, 42),
		textSize = 24,
	})
	currencyLabel = UiTheme.Label(pill, {
		name = "Amount",
		size = UDim2.new(1, -50, 1, 0),
		position = UDim2.fromOffset(42, 0),
		textSize = 22,
		align = Enum.TextXAlignment.Left,
		color = Colors.Accent,
	})

	local shown = janitor:Add(Instance.new("NumberValue"), "Destroy") :: NumberValue
	shown.Changed:Connect(function(value)
		if currencyLabel then
			currencyLabel.Text = Format.Comma(math.floor(value + 0.5))
		end
	end)
	local first = true
	Wallet.OnChanged(function(balance)
		if first then
			first = false
			shown.Value = balance
			return
		end
		UiTheme.Tween(shown, CURRENCY_ROLL_SECONDS, { Value = balance })
	end)
end

local function buildPlayCluster(host: Frame)
	local cluster = UiTheme.Frame(host, UDim2.fromOffset(380, 168), UDim2.new(0.5, 0, 1, -16), nil, "PlayCluster")
	cluster.AnchorPoint = Vector2.new(0.5, 1)
	cluster.BackgroundTransparency = 1
	UiTheme.BindScale(cluster)

	local modeRow = UiTheme.Frame(cluster, UDim2.fromOffset(380, 38), UDim2.new(), nil, "Modes")
	modeRow.BackgroundTransparency = 1
	for index, mode in MODES do
		local id = mode.id
		modeButtons[id] = UiTheme.Button(modeRow, {
			name = id,
			text = mode.label,
			color = Colors.Neutral,
			size = UDim2.fromOffset(186, 38),
			position = UDim2.fromOffset((index - 1) * 194, 0),
			textSize = 16,
			onClick = function()
				selectedMode = id
				paintQueue()
			end,
		})
	end

	playButton = UiTheme.Button(cluster, {
		name = "Play",
		text = "PLAY",
		color = Colors.Good,
		size = UDim2.fromOffset(380, 70),
		position = UDim2.fromOffset(0, 46),
		textSize = 32,
		onClick = onPlay,
	})

	statusLabel = UiTheme.Label(cluster, {
		name = "Status",
		size = UDim2.fromOffset(380, 26),
		position = UDim2.fromOffset(0, 122),
		textSize = 17,
	})
	subLabel = UiTheme.Label(cluster, {
		name = "Sub",
		size = UDim2.fromOffset(380, 20),
		position = UDim2.fromOffset(0, 146),
		textSize = 14,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
	})
end

local function buildMenu(host: Frame)
	local column = UiTheme.Frame(host, UDim2.fromOffset(120, 280), UDim2.new(0, 12, 0.5, 0), nil, "Menu")
	column.AnchorPoint = Vector2.new(0, 0.5)
	column.BackgroundTransparency = 1
	UiTheme.BindScale(column)
	UiTheme.New("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, column)
	menu = column
end

local function applyRound(data: any)
	if type(data) ~= "table" or type(data.phase) ~= "string" then
		return
	end
	inMatch = IN_MATCH_PHASES[data.phase] == true and RoundView.InMatch(data, Players.LocalPlayer.UserId)
	if root then
		root.Visible = not inMatch
	end
	if inMatch then
		LobbyController:ClosePanel()
	end
end

local function applyQueue(data: any)
	if type(data) ~= "table" then
		return
	end
	queue.inQueue = data.inQueue == true
	queue.open = data.open ~= false
	queue.size = if type(data.size) == "number" then data.size else 0
	queue.max = if type(data.max) == "number" then data.max else queue.max
	queue.needed = if type(data.needed) == "number" then data.needed else queue.needed
	queue.mode = if data.mode == "Teams" then "Teams" else "FFA"
	if type(data.sizes) == "table" then
		queue.sizes = {
			FFA = if type(data.sizes.FFA) == "number" then data.sizes.FFA else 0,
			Teams = if type(data.sizes.Teams) == "number" then data.sizes.Teams else 0,
		}
	end
	queue.deadline = if type(data.startsIn) == "number" then os.clock() + data.startsIn else nil
	paintQueue()
end

function LobbyController:Init() end

function LobbyController:Start()
	local gui = janitor:Add(UiTheme.Screen("LobbyUi", 10, false), "Destroy") :: ScreenGui
	root = UiTheme.Frame(gui, UDim2.fromScale(1, 1), nil, nil, "Root")
	local host = root :: Frame
	host.BackgroundTransparency = 1

	buildCurrency(host)
	buildMenu(host)
	buildPlayCluster(host)
	paintQueue()

	for _, spec in pendingSpecs do
		addPanel(spec)
	end
	table.clear(pendingSpecs)

	janitor:Add(QueueState.OnClientEvent:Connect(applyQueue))
	janitor:Add(RoundState.OnClientEvent:Connect(applyRound))

	local nextPaint = 0
	janitor:Add(RunService.Heartbeat:Connect(function()
		if not queue.inQueue or queue.deadline == nil then
			return
		end
		local now = os.clock()
		if now < nextPaint then
			return
		end
		nextPaint = now + STATUS_REPAINT_SECONDS
		paintQueue()
	end))

	RequestQueue:Fire({})
	RequestRoundState:Fire({})
end

return LobbyController
