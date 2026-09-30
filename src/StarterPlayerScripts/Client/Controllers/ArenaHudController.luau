--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local HudFolder = script.Parent:WaitForChild("ArenaHud")
local HudDock = require(HudFolder:WaitForChild("HudDock"))
local HudPlayers = require(HudFolder:WaitForChild("HudPlayers"))
local HudScale = require(HudFolder:WaitForChild("HudScale"))
local HudState = require(HudFolder:WaitForChild("HudState"))
local HudStyle = require(HudFolder:WaitForChild("HudStyle"))
local HudTop = require(HudFolder:WaitForChild("HudTop"))
local HudTypes = require(HudFolder:WaitForChild("HudTypes"))
local HudWeapons = require(HudFolder:WaitForChild("HudWeapons"))
local HudWidgets = require(HudFolder:WaitForChild("HudWidgets"))

export type TankRow = HudTypes.TankRow
export type View = HudTypes.View
export type Handlers = HudTypes.Handlers

local ArenaHudController = {}

local janitor = Janitor.new()

local function paintPresence(view: View)
	local playing = view.participant and view.alive
	local state = if playing then "play" elseif view.participant then "dead" else "watch"
	if not HudState.Changed("presence", state) then
		return
	end
	if HudState.dockRoot then
		HudState.dockRoot.Visible = playing
	end
	if not playing then
		HudWeapons.SetGridOpen(false)
		HudWidgets.ReleaseAll()
	end
	HudTop.SetSpectating(not playing, view.participant)
end

-- Pixels of the screen bottom the dock covers, so the arena camera can keep the ground floor above it.
function ArenaHudController:GetBottomInset(): number
	local host, frame = HudState.root, HudState.dockRoot
	if not host or not frame or not host.Visible or not frame.Visible then
		return 0
	end
	return math.max(0, host.AbsolutePosition.Y + host.AbsoluteSize.Y - frame.AbsolutePosition.Y)
end

function ArenaHudController:SetHandlers(value: Handlers)
	HudState.handlers = value
end

function ArenaHudController:SetVisible(visible: boolean)
	local host = HudState.root
	if not host or host.Visible == visible then
		return
	end
	host.Visible = visible
	if visible then
		return
	end
	HudState.Reset()
	HudPlayers.Clear()
	HudWeapons.SetGridOpen(false)
	HudTop.Reset()
	HudDock.Reset()
end

function ArenaHudController:Update(view: View)
	local host = HudState.root
	if not host or not host.Visible then
		return
	end
	HudTop.PaintTurn(view)
	HudTop.PaintWind(view.wind)
	HudPlayers.Sync(view.rows)
	HudPlayers.Paint(view.rows, view.meUserId)
	paintPresence(view)
	local canAct = view.myTurn and view.alive
	if HudState.Changed("controls", canAct) then
		HudWidgets.SetControlsEnabled(canAct)
	end
	HudDock.PaintVitals(view)
	HudDock.PaintDials(view)
	HudWeapons.Paint(view)
	HudDock.PaintFire(view)
end

function ArenaHudController:Init() end

function ArenaHudController:Start()
	HudState.keyboard = UserInputService.KeyboardEnabled
	HudState.hoverEnabled = UserInputService.MouseEnabled
	local gui = janitor:Add(UiTheme.Screen("ArenaHud", HudStyle.DisplayOrder, false), "Destroy") :: ScreenGui
	local host = UiTheme.Frame(gui, UDim2.fromScale(1, 1), nil, nil, "Root")
	host.BackgroundTransparency = 1
	host.Visible = false
	HudState.root = host

	HudTop.Build(host)
	HudPlayers.Build(host)
	HudTop.BuildOverlays(host)
	HudWeapons.BuildDismiss(host)
	HudDock.Build(host)

	HudScale.Watch(janitor)
end

return ArenaHudController
