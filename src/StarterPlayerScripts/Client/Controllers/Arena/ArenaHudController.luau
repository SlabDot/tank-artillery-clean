--!strict
local ContentProvider = game:GetService("ContentProvider")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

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
-- Loaded in the lobby once the loading screen is gone, so match screens never appear with their art missing.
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
-- The top of the HUD hugs the screen edge unless it would sit under Roblox's own top-bar buttons; then it drops
-- just below them. Each listed frame's authored `TopFit` UIPadding takes the drop.
local TOP_FRAMES = { "Container_Up", "Button_Container" }
local TOP_FIT = "TopFit"
local TOP_GAP = 4

export type TankRow = HudTypes.TankRow
export type View = HudTypes.View
export type Handlers = HudTypes.Handlers

local ArenaHudController = {}

local janitor = Janitor.new()
local entrance: { { frame: GuiObject, from: UDim2, delay: number } } = {}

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
	HudState.Reset()
	HudPlayers.Clear()
	HudWeapons.SetGridOpen(false)
	HudWeapons.Reset()
	HudTop.Reset()
	HudDock.Reset()
	HudConfirm.Close()
end

function ArenaHudController:Update(view: View)
	local host = HudState.root
	if not host or not host.Visible then
		return
	end
	HudTop.PaintTurn(view)
	HudPlayers.Sync(view.rows, view.meUserId)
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
	HudTop.Bind(matchHeader)
	HudPlayers.Bind(matchHeader)
	HudDock.Bind(battle)
	HudWeapons.Bind(ClientReady.WaitForGui(INVENTORY_GUI))
	HudConfirm.Bind(ClientReady.WaitForGui(CONFIRM_GUI))
	return true
end

-- True when `frame`'s visible children all sit inside Roblox's free strip of the top bar.
local function clearOfTopbar(frame: GuiObject, inset: Rect): boolean
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") and child.Visible then
			local left, right = child.AbsolutePosition.X, child.AbsolutePosition.X + child.AbsoluteSize.X
			if left < inset.Min.X or right > inset.Max.X then
				return false
			end
		end
	end
	return true
end

local function fitTop(root: Instance)
	local inset = GuiService.TopbarInset
	for _, name in TOP_FRAMES do
		local frame = root:FindFirstChild(name)
		local padding = frame and frame:FindFirstChild(TOP_FIT)
		if frame and frame:IsA("GuiObject") and padding and padding:IsA("UIPadding") then
			local clear = inset.Height <= 0 or clearOfTopbar(frame, inset)
			padding.PaddingTop = UDim.new(0, if clear then TOP_GAP else inset.Max.Y + TOP_GAP)
		end
	end
end

local function watchTop(root: Instance)
	local function refit()
		fitTop(root)
	end
	janitor:Add(GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(refit), "Disconnect")
	local function watchCamera()
		local camera = Workspace.CurrentCamera
		if camera then
			janitor:Add(camera:GetPropertyChangedSignal("ViewportSize"):Connect(refit), "Disconnect", "TopViewport")
		end
		refit()
	end
	janitor:Add(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera), "Disconnect")
	watchCamera()
end

-- Waits out the loading screen, so the lobby's own art loads first.
local function preload(playerGui: Instance)
	ClientReady.WaitForLoadingDone()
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
	local matchRoot = HudState.matchRoot
	if matchRoot then
		watchTop(matchRoot)
	end
	task.spawn(preload, Players.LocalPlayer:WaitForChild("PlayerGui"))
end

return ArenaHudController
