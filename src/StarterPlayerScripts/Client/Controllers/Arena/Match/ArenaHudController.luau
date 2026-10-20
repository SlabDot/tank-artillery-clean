--!strict
local ContentProvider = game:GetService("ContentProvider")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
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
-- The game's own button at the top right: the header's free strip ends where it starts.
local SETTINGS_PATH = "Button_Container/settings_button"

export type TankRow = HudTypes.TankRow
export type View = HudTypes.View
export type Handlers = HudTypes.Handlers

local ArenaHudController = {}

local log = Log.new("ArenaHudController")

local janitor = Janitor.new()
local entrance: { { frame: GuiObject, from: UDim2, delay: number } } = {}
-- Refits the top of the HUD; set once the HUD is bound.
local refitTop: (() -> ())? = nil
-- The player is in the match with a living tank, so the dock is theirs (it still hides off their turn).
local dockPlaying = false

-- The dock (drive, fuel, weapon, FIRE) shows only while the player can act: kept simple, nothing on screen asks for
-- a press they can't make.
local function paintPresence(view: View)
	local playing = view.participant and view.alive
	dockPlaying = playing
	local shown = playing and view.canMove
	local state = if shown then "act" elseif playing then "wait" elseif view.participant then "dead" else "watch"
	if not HudState.Changed("presence", state) then
		return
	end
	local dock = HudState.dockRoot
	if dock then
		dock.Visible = shown
		local container = dock.Parent
		if shown and container and container:IsA("GuiObject") then
			HudFx.SlideIn(container, UDim2.fromOffset(0, HudStyle.Motion.EnterRise), 0)
		end
	end
	if not shown then
		HudWeapons.SetGridOpen(false)
		HudWidgets.ReleaseAll()
	end
end

-- Pixels of the screen bottom the dock covers, so the arena camera can keep the ground floor above it.
function ArenaHudController:GetBottomInset(): number
	local host, frame = HudState.root, HudState.bottomCover or HudState.dockRoot
	-- Measured even while the dock hides off the player's turn, so the camera's floor doesn't jump every turn.
	if not host or not frame or not host.Visible or not (frame.Visible or dockPlaying) then
		return 0
	end
	return math.max(0, host.AbsolutePosition.Y + host.AbsoluteSize.Y - frame.AbsolutePosition.Y)
end

-- Asks GIVE UP? (MatchLeaveConfirm) and leaves the match on yes; opened from the Settings panel's LEAVE MATCH.
function ArenaHudController:ConfirmLeave()
	HudConfirm.Open(function()
		local current = HudState.handlers
		if current then
			current.leave()
		end
	end)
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
	-- The header's width changes with its cards, so a new set of cards is fitted to the top bar again.
	if HudState.Changed("cardCount", #HudPlayers.Cards()) and refitTop then
		refitTop()
	end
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

-- An item's unscaled width in a frame `frameSize` big, its aspect constraint included.
local function itemWidth(item: GuiObject, frameSize: Vector2): number
	local width = item.Size.X.Scale * frameSize.X + item.Size.X.Offset
	local aspect = item:FindFirstChildOfClass("UIAspectRatioConstraint")
	if aspect then
		width = math.min(width, (item.Size.Y.Scale * frameSize.Y + item.Size.Y.Offset) * aspect.AspectRatio)
	end
	return width
end

-- The header row's unscaled width (the timer and every card in use, hidden or not) and the timer's part of it. The
-- row spills past the header frame, so the frame's own width undercounted it, and a header that just failed to fit
-- dropped under the top bar.
local function rowWidth(header: GuiObject, parent: GuiObject): (number, number)
	local width = itemWidth(header, parent.AbsoluteSize)
	local height = header.Size.Y.Scale * parent.AbsoluteSize.Y + header.Size.Y.Offset
	local aspect = header:FindFirstChildOfClass("UIAspectRatioConstraint")
	if aspect then
		height = math.min(height, width / aspect.AspectRatio)
	end
	local frameSize = Vector2.new(width, height)
	local timer = header:FindFirstChild(TIMER_PATH)
	local timerWidth = if timer and timer:IsA("GuiObject") then itemWidth(timer, frameSize) else 0
	local items = HudPlayers.Cards()
	local total = timerWidth
	for _, card in items do
		total += itemWidth(card, frameSize)
	end
	local layout = header:FindFirstChildOfClass("UIListLayout")
	local gaps = #items + (if timerWidth > 0 then 1 else 0) - 1
	if layout and gaps > 0 then
		total += (layout.Padding.Scale * width + layout.Padding.Offset) * gaps
	end
	return total, timerWidth
end

-- Where the header's free strip ends on the right: Roblox's buttons, or the game's settings button if sooner.
local function stripRight(root: Instance, inset: Rect): number
	local settings = HudWidgets.Find(root, SETTINGS_PATH) :: GuiObject?
	if settings and settings.Visible and settings.AbsoluteSize.X > 0 then
		return math.min(inset.Max.X, settings.AbsolutePosition.X)
	end
	return inset.Max.X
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
	local width, timerWidth = rowWidth(header, parent)
	-- The container's list layout centres the header, so the padding below is the only way to move it.
	local homeCentre = parent.AbsolutePosition.X + parent.AbsoluteSize.X / 2
	local left, right = inset.Min.X + TOPBAR_MARGIN, stripRight(root, inset) - TOPBAR_MARGIN
	local room = right - left
	local wanted = if inset.Height > 0 and width > 0 then room / width else 1
	local timerShare = if width > 0 then timerWidth / width else 0
	local cards = wanted >= CARDS_MIN_SCALE or timerShare <= 0
	HudPlayers.SetCardsHidden(not cards)
	if cards then
		fit.Scale = math.min(wanted, 1)
	else
		fit.Scale = math.clamp(room / (width * timerShare), TIMER_MIN_SCALE, 1)
	end
	-- Roblox's buttons take more of the left than the right, so a header kept on the screen's centre had only twice
	-- the smaller side; it slides toward the wider side just as far as it needs to stay inside the strip.
	local shown = (if cards then width else width * timerShare) * fit.Scale
	local centre = homeCentre
	-- A header too wide even for the strip drops under the top bar (fitTop), where it stays centred.
	if inset.Height > 0 and shown <= room then
		centre = math.clamp(homeCentre, left + shown / 2, math.max(left + shown / 2, right - shown / 2))
	end
	local padding = parent:FindFirstChild(TOP_FIT)
	if padding and padding:IsA("UIPadding") then
		local shift = centre - homeCentre
		padding.PaddingLeft = UDim.new(0, math.max(0, shift * 2))
		padding.PaddingRight = UDim.new(0, math.max(0, -shift * 2))
	end
end

local function fitTop(root: Instance)
	local inset = GuiService.TopbarInset
	fitHeader(root, inset)
	-- A new header scale only shows in AbsoluteSize after the next frame's layout.
	RunService.RenderStepped:Wait()
	local strip = Rect.new(inset.Min.X, inset.Min.Y, stripRight(root, inset), inset.Max.Y)
	for _, name in TOP_FRAMES do
		local frame = root:FindFirstChild(name)
		local padding = frame and frame:FindFirstChild(TOP_FIT)
		if frame and frame:IsA("GuiObject") and padding and padding:IsA("UIPadding") then
			local clear = inset.Height <= 0 or clearOfTopbar(frame, if name == "Container_Up" then strip else inset)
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
		log:Info("match HUD art preload failed: %s; it loads on first show instead", tostring(err))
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
