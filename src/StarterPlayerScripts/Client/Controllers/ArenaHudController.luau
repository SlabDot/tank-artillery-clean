--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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

local MATCH_GUI = "MatchHud"
local INVENTORY_GUI = "MatchWeaponGrid"
local MATCH_ROOT = "HUD_1"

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
	local host, frame = HudState.root, HudState.bottomCover or HudState.dockRoot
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
	if HudState.matchRoot then
		HudState.matchRoot.Visible = visible
	end
	if visible then
		return
	end
	HudState.Reset()
	HudPlayers.Clear()
	HudWeapons.SetGridOpen(false)
	HudWeapons.Reset()
	HudTop.Reset()
	HudDock.Reset()
end

function ArenaHudController:Update(view: View)
	local host = HudState.root
	if not host or not host.Visible then
		return
	end
	HudTop.PaintTurn(view)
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

local function bindMatchHud(): boolean
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = playerGui:WaitForChild(MATCH_GUI)
	local root = HudWidgets.Find(gui, MATCH_ROOT)
	local header = HudWidgets.Find(gui, `{MATCH_ROOT}/Container_Up/match_header`)
	local battle = HudWidgets.Find(gui, `{MATCH_ROOT}/Container_Bottom/Battle_HUD`)
	if not root or not header or not battle then
		return false
	end
	root.Visible = false
	HudState.matchRoot = root
	HudTop.Bind(header)
	HudPlayers.Bind(header)
	HudDock.Bind(battle)
	HudWeapons.Bind(playerGui:WaitForChild(INVENTORY_GUI))
	return true
end

function ArenaHudController:Init() end

function ArenaHudController:Start()
	if not bindMatchHud() then
		return
	end
	local gui = janitor:Add(UiTheme.Screen("ArenaHud", HudStyle.DisplayOrder, false), "Destroy") :: ScreenGui
	local host = UiTheme.Frame(gui, UDim2.fromScale(1, 1), nil, nil, "Root")
	host.BackgroundTransparency = 1
	host.Visible = false
	HudState.root = host

	HudTop.BuildOverlays(host)
	HudWeapons.BuildBlurb(host)

	HudScale.Watch(janitor)
end

return ArenaHudController
