--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))

local RoundState = Packet("RoundState")
local RequestRoundState = Packet("RequestRoundState")

local Colors = UiTheme.Colors

local MENU_BUTTON_SIZE = UDim2.fromOffset(120, 44)
local IN_MATCH_PHASES = { Countdown = true, Active = true, Ending = true }
-- Panels the designed lobby HUD has no button for yet; they live in a small side column.
local DESIGNED_PANELS = {
	{ id = "Stats", title = "Stats", icon = "📊", order = 50 },
	{ id = "WinStreaks", title = "Streaks", icon = "🔥", order = 60 },
}
-- Opened from the designed HUD instead, so they get no column button.
local HUD_PANELS = { Shop = true }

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
local panels: { [string]: Panel } = {}
local pendingSpecs: { PanelSpec } = {}
local openPanelId: string? = nil
local inMatch = false

function LobbyController:GetMode(): string
	local queue = Loader.QueueController
	return if queue then queue:GetMode() else RoundConfig.DefaultMode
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
		UiFocus.Unfocus("CodePanel")
	end
end

function LobbyController:OpenPanel(id: string)
	local panel = panels[id]
	if not panel or inMatch then
		return
	end
	self:ClosePanel()
	LobbyPanels.Close()
	openPanelId = id
	panel.window.backdrop.Visible = true
	UiFocus.Focus("CodePanel")
	if panel.spec.onOpen then
		panel.spec.onOpen()
	end
end

-- Opens a panel built from an authored ScreenGui (see LobbyPanels), closing any code-built one first.
function LobbyController:OpenDesigned(name: string)
	if inMatch then
		return
	end
	self:ClosePanel()
	LobbyPanels.Open(name)
end

local function addMenuButton(id: string, title: string, icon: string, order: number, onClick: () -> ())
	local column = menu
	if not column then
		return
	end
	UiTheme.Button(column, {
		name = id,
		text = `{icon} {title}`,
		color = Colors.PanelLight,
		size = MENU_BUTTON_SIZE,
		textSize = 16,
		layoutOrder = order,
		onClick = onClick,
	})
end

local function addPanel(spec: PanelSpec)
	local host = root
	if not host or panels[spec.id] then
		return
	end
	local window = UiTheme.Window(host, spec.title, spec.size or Vector2.new(560, 420), function()
		LobbyController:ClosePanel()
	end)
	janitor:Add(window.backdrop, "Destroy")
	panels[spec.id] = { spec = spec, window = window }
	spec.build(window.body)
	if HUD_PANELS[spec.id] then
		return
	end
	addMenuButton(spec.id, spec.title, spec.icon, spec.order, function()
		if openPanelId == spec.id then
			LobbyController:ClosePanel()
		else
			LobbyController:OpenPanel(spec.id)
		end
	end)
end

function LobbyController:RegisterPanel(spec: PanelSpec)
	if root then
		addPanel(spec)
		return
	end
	table.insert(pendingSpecs, spec)
end

local function buildMenu(host: Frame)
	local column = UiTheme.Frame(host, UDim2.fromOffset(120, 300), UDim2.new(1, -12, 0.78, 0), nil, "Menu")
	column.AnchorPoint = Vector2.new(1, 0.5)
	column.BackgroundTransparency = 1
	UiTheme.BindScale(column)
	UiFocus.RegisterHud(column, UDim2.fromScale(0.3, 0))
	UiTheme.New("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, column)
	menu = column
	for _, entry in DESIGNED_PANELS do
		addMenuButton(entry.id, entry.title, entry.icon, entry.order, function()
			if LobbyPanels.Current() == entry.id then
				LobbyPanels.Close(entry.id)
			else
				LobbyController:OpenDesigned(entry.id)
			end
		end)
	end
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
		LobbyPanels.Close()
	end
end

function LobbyController:Init() end

function LobbyController:Start()
	local gui = janitor:Add(UiTheme.Screen("LobbyUi", 10, false), "Destroy") :: ScreenGui
	root = UiTheme.Frame(gui, UDim2.fromScale(1, 1), nil, nil, "Root")
	local host = root :: Frame
	host.BackgroundTransparency = 1
	buildMenu(host)

	for _, spec in pendingSpecs do
		addPanel(spec)
	end
	table.clear(pendingSpecs)

	janitor:Add(RoundState.OnClientEvent:Connect(applyRound), "Disconnect")
	RequestRoundState:Fire({})
end

return LobbyController
