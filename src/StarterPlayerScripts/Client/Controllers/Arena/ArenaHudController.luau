--!strict
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)

local HudFolder = script.Parent:WaitForChild("Hud")
local HudConfirm = require(HudFolder:WaitForChild("HudConfirm"))
local HudDock = require(HudFolder:WaitForChild("HudDock"))
local HudFx = require(HudFolder:WaitForChild("HudFx"))
local HudPlayers = require(HudFolder:WaitForChild("HudPlayers"))
local HudScale = require(HudFolder:WaitForChild("HudScale"))
local HudState = require(HudFolder:WaitForChild("HudState"))
local HudStyle = require(HudFolder:WaitForChild("HudStyle"))
local HudTop = require(HudFolder:WaitForChild("HudTop"))
local HudTypes = require(HudFolder:WaitForChild("HudTypes"))
local HudWeapons = require(HudFolder:WaitForChild("HudWeapons"))
local HudWidgets = require(HudFolder:WaitForChild("HudWidgets"))
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))

local MATCH_GUI = "MatchHud"
local INVENTORY_GUI = "MatchWeaponGrid"
local CONFIRM_GUI = "MatchLeaveConfirm"
-- Loaded while the player is still in the lobby, so match screens never appear with their art missing.
local PRELOAD_GUIS = {
	"MatchHud",
	"MatchWeaponGrid",
	"MatchVersus",
	"MatchRoundWon",
	"MatchRoundLost",
	"MatchWeaponDraft",
	"MatchScoreboard",
	"MatchStickers",
	"MatchTeamHeader",
	"MatchLeaveConfirm",
	"MatchResults",
}
local MATCH_ROOT = "HUD_1"
-- How far the header slides up while a first-match hint takes its place.
local HEADER_TUCK = UDim2.fromScale(0, -0.45)

export type TankRow = HudTypes.TankRow
export type View = HudTypes.View
export type Handlers = HudTypes.Handlers

local ArenaHudController = {}

local janitor = Janitor.new()
local entrance: { { frame: GuiObject, from: UDim2, delay: number } } = {}
local header: GuiObject? = nil
local headerHome: UDim2? = nil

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
		for _, part in entrance do
			HudFx.SlideIn(part.frame, part.from, part.delay)
		end
		return
	end
	if header and headerHome then
		header.Position = headerHome
	end
	HudState.Reset()
	HudPlayers.Clear()
	HudWeapons.SetGridOpen(false)
	HudWeapons.Reset()
	HudTop.Reset()
	HudDock.Reset()
	HudConfirm.Close()
end

-- Slides the top header (turn timer and player labels) out of the way, or back.
function ArenaHudController:SetHeaderTucked(tucked: boolean)
	local frame, home = header, headerHome
	if not frame or not home then
		return
	end
	local direction = if tucked then Enum.EasingDirection.In else Enum.EasingDirection.Out
	local info = TweenInfo.new(HudStyle.Motion.SlideSeconds, Enum.EasingStyle.Back, direction)
	TweenService:Create(frame, info, { Position = if tucked then home + HEADER_TUCK else home }):Play()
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
	local gui = ClientReady.WaitForGui(MATCH_GUI)
	local root = HudWidgets.Find(gui, MATCH_ROOT)
	local matchHeader = HudWidgets.Find(gui, `{MATCH_ROOT}/Container_Up/match_header`)
	local battle = HudWidgets.Find(gui, `{MATCH_ROOT}/Container_Bottom/Battle_HUD`)
	if not root or not matchHeader or not battle then
		return false
	end
	root.Visible = false
	HudState.matchRoot = root
	local motion = HudStyle.Motion
	for _, part in {
		{ name = "Container_Up", from = UDim2.fromOffset(0, -motion.EnterDrop), delay = 0, away = UDim2.fromScale(0, -0.5) },
		{
			name = "Button_Container",
			from = UDim2.fromOffset(0, -motion.EnterDrop),
			delay = motion.EnterDelay,
			away = UDim2.fromScale(0, -0.5),
		},
		{
			name = "Container_Bottom",
			from = UDim2.fromOffset(0, motion.EnterRise),
			delay = motion.EnterDelay,
			away = UDim2.fromScale(0, 0.5),
		},
	} do
		local frame = root:FindFirstChild(part.name)
		if frame and frame:IsA("GuiObject") then
			HudFx.Remember(frame)
			table.insert(entrance, { frame = frame, from = part.from, delay = part.delay })
			UiFocus.RegisterHud(frame, part.away)
		end
	end
	header = matchHeader
	headerHome = matchHeader.Position
	HudTop.Bind(matchHeader)
	HudPlayers.Bind(matchHeader)
	HudDock.Bind(battle)
	HudWeapons.Bind(ClientReady.WaitForGui(INVENTORY_GUI))
	HudConfirm.Bind(ClientReady.WaitForGui(CONFIRM_GUI))
	return true
end

local function preload(playerGui: Instance)
	local guis = {}
	for _, name in PRELOAD_GUIS do
		local gui = playerGui:FindFirstChild(name)
		if gui then
			table.insert(guis, gui)
		end
	end
	local ok, err = pcall(function()
		ContentProvider:PreloadAsync(guis)
	end)
	if not ok then
		warn(`[ArenaHudController] preload failed: {err}`)
	end
end

function ArenaHudController:Init() end

function ArenaHudController:Start()
	if not bindMatchHud() then
		return
	end
	HudState.root = HudState.matchRoot

	HudScale.Watch(janitor)
	task.spawn(preload, Players.LocalPlayer:WaitForChild("PlayerGui"))
end

return ArenaHudController
