--!strict
local ContentProvider = game:GetService("ContentProvider")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")

local HudConfirm = require("../Hud/HudConfirm")
local HudContinue = require("../Hud/HudContinue")
local HudSpectate = require("../Hud/HudSpectate")
local HudDock = require("../Hud/HudDock")
local HudFx = require("../Hud/HudFx")
local HudPlayers = require("../Hud/HudPlayers")
local HudScale = require("../Hud/HudScale")
local HudState = require("../Hud/HudState")
local HudStyle = require("../Hud/HudStyle")
local HudTop = require("../Hud/HudTop")
local HudTypes = require("../Hud/HudTypes")
local HudWeapons = require("../Hud/HudWeapons")
local HudWidgets = require("../Hud/HudWidgets")
local HudWind = require("../Hud/HudWind")
local InputMode = require("../../Core/System/InputMode")
local UiFocus = require("../../Core/Ui/UiFocus")

local MATCH_GUI = "MatchHud"
local INVENTORY_GUI = "MatchWeaponGrid"
local CONFIRM_GUI = "MatchLeaveConfirm"
-- Loaded in the lobby once the loading screen is gone, so match screens never appear with their art missing.
local PRELOAD_GUIS = {
	"MatchHud",
	"MatchWeaponGrid",
	"MatchVersus",
	"MatchRoundWon",
	"MatchWeaponRoll",
	"MatchScoreboard",
	"MatchStickers",
	"MatchLeaveConfirm",
	"MatchResults",
}
local MATCH_ROOT = "HUD_1"
-- The top of the HUD hugs the screen edge unless it would sit under Roblox's own top-bar buttons; then it drops
-- just below them. Each listed frame's authored `TopFit` UIPadding takes the drop.
local TOP_FRAMES = { "Container_Up", "Button_Container", "Wind_Container" }
local TOP_FIT = "TopFit"
local TOP_GAP = 4
-- The match header shrinks only as far as it must to fit Roblox's free strip of the top bar and stay at the very top.
-- Below CARDS_MIN_SCALE the player cards would be too small to read, so only the timer stays up there (the tank tags
-- still show health); only when even the timer at TIMER_MIN_SCALE would not fit does the header drop below the bar.
local CARDS_MIN_SCALE = 0.72
local TIMER_MIN_SCALE = 0.6
local TIMER_PATH = "time_label"
-- Pixels kept between the header and Roblox's buttons on either side.
local TOPBAR_MARGIN = 6
local HEADER_PATH = "Container_Up/match_header"
local HEADER_SCALE = "TouchFit"

export type TankRow = HudTypes.TankRow
export type View = HudTypes.View
export type Handlers = HudTypes.Handlers

local ArenaHudController = {}

local janitor = Janitor.new()
local entrance: { { frame: GuiObject, from: UDim2, delay: number } } = {}
-- Refits the top of the HUD; set once the HUD is bound.
local refitTop: (() -> ())? = nil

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
		-- Sizes read zero while hidden, so the top is fitted again once it shows.
		if refitTop then
			refitTop()
		end
		return
	end
	HudState.Reset()
	HudPlayers.Clear()
	HudWeapons.SetGridOpen(false)
	HudWeapons.Reset()
	HudTop.Reset()
	HudWind.Reset()
	HudDock.Reset()
	HudConfirm.Close()
	HudSpectate.Reset()
	HudContinue.Reset()
end

function ArenaHudController:Update(view: View)
	local host = HudState.root
	if not host or not host.Visible then
		return
	end
	HudTop.PaintTurn(view)
	HudWind.Paint(view)
	HudPlayers.Sync(view.rows, view.meUserId)
	HudPlayers.Paint(view.rows, view.meUserId)
	paintPresence(view)
	HudSpectate.Paint(view)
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
			name = "Wind_Container",
			from = UDim2.fromOffset(-motion.EnterDrop, 0),
			delay = motion.EnterDelay,
			away = UDim2.fromScale(-0.3, 0),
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
	HudWind.Bind(HudWidgets.Find(gui, `{MATCH_ROOT}/Wind_Container/wind_gauge`))
	HudPlayers.Bind(matchHeader)
	HudDock.Bind(battle)
	HudSpectate.Bind(HudWidgets.Find(gui, `{MATCH_ROOT}/spectate`))
	HudContinue.Bind(HudWidgets.Find(gui, `{MATCH_ROOT}/continue_panel`))
	HudWeapons.Bind(ClientReady.WaitForGui(INVENTORY_GUI))
	HudConfirm.Bind(ClientReady.WaitForGui(CONFIRM_GUI))
	return true
end

-- True when `frame`'s visible children all sit inside Roblox's free strip of the top bar.
local function clearOfTopbar(frame: GuiObject, inset: Rect): boolean
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") and child.Visible then
			-- A laid-out row (the match header) counts by what it shows, not its full width: with its cards hidden
			-- only the timer is there.
			if child:FindFirstChildOfClass("UIListLayout") then
				if not clearOfTopbar(child, inset) then
					return false
				end
				continue
			end
			local left, right = child.AbsolutePosition.X, child.AbsolutePosition.X + child.AbsoluteSize.X
			if left < inset.Min.X or right > inset.Max.X then
				return false
			end
		end
	end
	return true
end

local function fitHeader(root: Instance, inset: Rect)
	local header = HudWidgets.Find(root, HEADER_PATH) :: GuiObject?
	if not header then
		return
	end
	local scale = header:FindFirstChild(HEADER_SCALE) :: UIScale?
	if not scale then
		scale = UiTheme.New("UIScale", { Name = HEADER_SCALE }, header)
	end
	local fit = scale :: UIScale
	-- The unscaled width comes from the layout, not AbsoluteSize, which lags a frame behind a new scale; reading it
	-- back made repeated fits shrink the header further each time.
	local parent = header.Parent :: GuiObject
	local aspect = header:FindFirstChildOfClass("UIAspectRatioConstraint")
	local width = header.Size.X.Scale * parent.AbsoluteSize.X + header.Size.X.Offset
	if aspect then
		width = math.min(width, (header.Size.Y.Scale * parent.AbsoluteSize.Y + header.Size.Y.Offset) * aspect.AspectRatio)
	end
	local centre = parent.AbsolutePosition.X + parent.AbsoluteSize.X * header.Position.X.Scale + header.Position.X.Offset
	local room = math.min(centre - inset.Min.X, inset.Max.X - centre) - TOPBAR_MARGIN
	local wanted = if inset.Height > 0 and width > 0 then room * 2 / width else 1
	local timer = header:FindFirstChild(TIMER_PATH)
	local timerShare = if timer and timer:IsA("GuiObject") and header.AbsoluteSize.X > 0
		then timer.AbsoluteSize.X / header.AbsoluteSize.X
		else 0
	local cards = wanted >= CARDS_MIN_SCALE or timerShare <= 0
	HudPlayers.SetCardsHidden(not cards)
	if cards then
		fit.Scale = math.min(wanted, 1)
	else
		fit.Scale = math.clamp(room * 2 / (width * timerShare), TIMER_MIN_SCALE, 1)
	end
end

local function fitTop(root: Instance)
	local inset = GuiService.TopbarInset
	fitHeader(root, inset)
	-- A new header scale only shows in AbsoluteSize after the next frame's layout.
	RunService.RenderStepped:Wait()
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
		task.spawn(fitTop, root)
	end
	refitTop = refit
	janitor:Add(GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(refit), "Disconnect")
	janitor:Add(InputMode.Changed:Connect(refit), "Disconnect")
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
