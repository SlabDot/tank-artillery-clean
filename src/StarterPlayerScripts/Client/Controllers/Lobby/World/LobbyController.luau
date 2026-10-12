--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local RoundConfig = require(ReplicatedStorage.Shared.Config.Match.RoundConfig)
local RoundView = require(ReplicatedStorage.Shared.Util.Match.RoundView)
local UiTheme = require(ReplicatedStorage.Shared.Util.Ui.UiTheme)
local LobbyPanels = require(script.Parent.Parent:WaitForChild("LobbyPanels"))
local UiFocus = require(script.Parent.Parent.Parent:WaitForChild("Core"):WaitForChild("Ui"):WaitForChild("UiFocus"))

local RoundState = Packet("RoundState")
local RequestRoundState = Packet("RequestRoundState")

local IN_MATCH_PHASES = { Countdown = true, Active = true, Ending = true }
-- The same layer as the authored panels, above the focus shade.
local PANEL_ORDER = 20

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
	UiFocus.Focus("CodePanel", function()
		LobbyController:ClosePanel()
	end)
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

local function addPanel(spec: PanelSpec)
	local host = root
	if not host or panels[spec.id] then
		return
	end
	local window = UiTheme.Window(host, spec.title, spec.size or Vector2.new(560, 420), function()
		LobbyController:ClosePanel()
	end)
	janitor:Add(window.backdrop, "Destroy")
	-- UiFocus already dims the screen behind every panel.
	window.backdrop.BackgroundTransparency = 1
	panels[spec.id] = { spec = spec, window = window }
	spec.build(window.body)
end

function LobbyController:RegisterPanel(spec: PanelSpec)
	if root then
		addPanel(spec)
		return
	end
	table.insert(pendingSpecs, spec)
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
	local gui = janitor:Add(UiTheme.Screen("LobbyUi", PANEL_ORDER, false), "Destroy") :: ScreenGui
	root = UiTheme.Frame(gui, UDim2.fromScale(1, 1), nil, nil, "Root")
	local host = root :: Frame
	host.BackgroundTransparency = 1

	for _, spec in pendingSpecs do
		addPanel(spec)
	end
	table.clear(pendingSpecs)

	janitor:Add(RoundState.OnClientEvent:Connect(applyRound), "Disconnect")
	RequestRoundState:Fire({})
end

return LobbyController
