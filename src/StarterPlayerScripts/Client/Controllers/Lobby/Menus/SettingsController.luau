--!strict
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ClientSettings = require("@game/ReplicatedStorage/Shared/Util/Data/ClientSettings")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local SettingsConfig = require("@game/ReplicatedStorage/Shared/Config/Core/SettingsConfig")
local LobbyPanels = require("../LobbyPanels")
local UiMotion = require("../../Core/Ui/UiMotion")
local InputMode = require("../../Core/System/InputMode")

local ToggleSetting = Packet("ToggleSetting", Packet.Any)
local SetSettingValue = Packet("SetSettingValue", Packet.Any)
local PlayerStats = Packet("PlayerStats")
local RequestPlayerStats = Packet("RequestPlayerStats")

-- Volume points one D-pad press moves a selected volume bar.
local GAMEPAD_VOLUME_STEP = 10
local GUI_NAME = "LobbySettings"
local PANEL_NAME = "Settings"
local ROW_NAME = "setting_frame"
local TOGGLE_ROW_NAME = "toggle_frame"
local PROFILE_ROW_NAME = "profile_frame"
-- Holds two `stat_cell`s; one row is cloned per pair of ACCOUNT_STATS.
local STATS_ROW_NAME = "stats_row"
-- The gamepad controls (CURSOR MODE and its View button), in the Game tab.
local CONTROLS_ROW_NAME = "controls_row"
-- A row with this attribute only shows while the player is on a gamepad.
local GAMEPAD_ONLY_ATTRIBUTE = "GamepadOnly"
-- Leaving a match lives here rather than on the match HUD, which is kept to aim, move and fire.
local LEAVE_HOLDER_NAME = "leave_background"
local LEAVE_BUTTON_NAME = "leave_button"
local IN_MATCH_ATTRIBUTE = "InMatch"
-- Set on buttons_frame in Studio: the open tab swaps to this image instead of the others darkening.
local ACTIVE_TAB_ATTRIBUTE = "ActiveImage"
-- An authored UIStroke on each tab, switched on only for the open one.
local ACTIVE_OUTLINE_NAME = "ActiveOutline"
-- The authored instance name really contains a slash, so it is looked up whole, not as a path.
local BAR_NAME = "ProgressBar/barbkg"
local MASK_EDGE = 0.496
local INACTIVE_TAB_DARKEN = 0.35
local INACTIVE_TAB_SCALE = 0.92
local TAB_SECONDS = 0.18
local FILL_SECONDS = 0.22
local ROW_HOVER = 1.02
local ROW_PRESS = 0.97
local OFF_TEXT_FADE = 0.45
local TOGGLE_POP = 1.12
-- A tap on the switch can also reach the row underneath; presses this close together count once.
local TOGGLE_DEBOUNCE = 0.15
-- On a tab without RESET the list runs down to here (a fraction of the background) instead of stopping above it.
local FULL_LIST_BOTTOM = 0.95

type TabId = "Audio" | "Game" | "Account"
type Row = {
	frame: GuiObject,
	percent: TextLabel?,
	value: TextLabel?,
	toggle: GuiObject?,
	bar: GuiObject?,
	mask: UIGradient?,
}
type AddRow = (tab: TabId, title: string, template: GuiObject?) -> Row
type AddFrame = (tab: TabId, template: GuiObject) -> GuiObject
type StatSnapshot = { stats: { [string]: any }, topWeapons: { any }, tank: any }

local function statNumber(value: any): number
	return math.max(0, tonumber(value) or 0)
end

-- The account tab's career cards, filled from the PlayerStats snapshot. Icons match the Profile panel's stat cards.
local ACCOUNT_STATS: { { title: string, icon: string, read: (StatSnapshot) -> string } } = {
	{
		title = "Matches",
		icon = "rbxassetid://70531758830992",
		read = function(s) return Format.Comma(statNumber(s.stats.matches)) end,
	},
	{
		title = "Win Rate",
		icon = "rbxassetid://127347580173138",
		read = function(s) return `{statNumber(s.stats.winRate)}%` end,
	},
	{
		title = "Kills",
		icon = "rbxassetid://118158497437578",
		read = function(s) return Format.Comma(statNumber(s.stats.kills)) end,
	},
	{
		title = "K/D",
		icon = "rbxassetid://70664032117325",
		read = function(s) return string.format("%.1f", statNumber(s.stats.kd)) end,
	},
	{
		title = "Total Damage",
		icon = "rbxassetid://131356240191865",
		read = function(s) return Format.Comma(statNumber(s.stats.damage)) end,
	},
	{
		title = "Avg Damage",
		icon = "rbxassetid://131356240191865",
		read = function(s) return Format.Comma(statNumber(s.stats.avgDamage)) end,
	},
	{
		title = "Accuracy",
		icon = "rbxassetid://138413079574782",
		read = function(s) return `{statNumber(s.stats.accuracy)}%` end,
	},
	{
		title = "Best Streak",
		icon = "rbxassetid://138510664454338",
		read = function(s) return tostring(statNumber(s.stats.bestWinStreak)) end,
	},
	{
		title = "Favorite Weapon",
		icon = "rbxassetid://116177259588869",
		read = function(s)
			local top = s.topWeapons[1]
			return if type(top) == "table" and type(top.name) == "string" then string.upper(top.name) else "-"
		end,
	},
	{
		title = "Tank",
		icon = "rbxassetid://73479603818298",
		read = function(s) return if type(s.tank) == "string" then string.upper(s.tank) else "-" end,
	},
}

local TABS: { { id: TabId, button: string } } = {
	{ id = "Audio", button = "first_button" },
	{ id = "Game", button = "second_button" },
	{ id = "Account", button = "third_Button" },
}

local player = Players.LocalPlayer

local SettingsController = {}

local log = Log.new("SettingsController")

local postEffectDefaults: { [Instance]: boolean } = {}
local uiJanitor = Janitor.new()
local panelRoot: GuiObject? = nil
local leaveHolder: GuiObject? = nil
local currentTab: TabId = "Audio"
local showTab: ((TabId) -> ())? = nil

local appliers: { [string]: (boolean) -> () } = {
	Graphics = function(high)
		Lighting.GlobalShadows = high
		for _, effect in Lighting:GetChildren() do
			if effect:IsA("PostEffect") then
				if postEffectDefaults[effect] == nil then
					postEffectDefaults[effect] = effect.Enabled
				end
				effect.Enabled = high and postEffectDefaults[effect]
			end
		end
	end,
}

local function isPress(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

local function onClick(janitor: any, target: Instance?, callback: () -> ())
	if not target then
		return
	end
	if target:IsA("GuiButton") then
		janitor:Add(target.Activated:Connect(callback))
	elseif target:IsA("GuiObject") then
		janitor:Add(target.InputBegan:Connect(function(input)
			if isPress(input) then
				callback()
			end
		end))
	end
end

local function guiChild(parent: Instance?, name: string): GuiObject?
	local child = parent and parent:FindFirstChild(name)
	return if child and child:IsA("GuiObject") then child else nil
end

local function textChild(parent: Instance, name: string): TextLabel?
	local child = parent:FindFirstChild(name)
	return if child and child:IsA("TextLabel") then child else nil
end

local function ensureMask(fill: Instance?): UIGradient?
	if not fill then
		return nil
	end
	local mask = fill:FindFirstChildOfClass("UIGradient")
	if mask then
		return mask
	end
	local created = Instance.new("UIGradient")
	created.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.494, 0),
		NumberSequenceKeypoint.new(0.498, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	created.Parent = fill
	return created
end

-- A drag sets the bar directly so it stays under the finger; everything else glides.
local function setRow(row: Row, fraction: number, text: string, instant: boolean?)
	local mask = row.mask
	if mask then
		local offset = Vector2.new(math.clamp(fraction, 0, 1) - MASK_EDGE, 0)
		if instant then
			mask.Offset = offset
		else
			UiMotion.Fill(mask, offset, FILL_SECONDS)
		end
	end
	if row.percent then
		row.percent.Text = text
	end
end

local function makeRow(janitor: any, template: GuiObject, scroll: ScrollingFrame, order: number, title: string): Row
	local frame = template:Clone()
	frame.LayoutOrder = order
	local bar = guiChild(frame, BAR_NAME)
	local nameLabel = textChild(frame, "setting_name")
	if nameLabel then
		nameLabel.Text = string.upper(title)
	end
	frame.Parent = scroll
	janitor:Add(frame)
	return {
		frame = frame,
		percent = textChild(frame, "setting_percentage"),
		value = textChild(frame, "setting_value"),
		toggle = guiChild(frame, "toggle"),
		bar = bar,
		mask = ensureMask(bar and bar:FindFirstChild("BarMoving")),
	}
end

-- Fires with the mirrored value now if it exists, then on every change.
local function watch(janitor: any, folder: Instance, key: string, callback: (any) -> ())
	local function attach(child: Instance)
		if child.Name ~= key or not child:IsA("ValueBase") then
			return
		end
		callback((child :: any).Value)
		janitor:Add((child :: any).Changed:Connect(callback))
	end
	local existing = folder:FindFirstChild(key)
	if existing then
		attach(existing)
	end
	janitor:Add(folder.ChildAdded:Connect(attach))
end

local function bindVolume(
	janitor: any,
	row: Row,
	volume: SettingsConfig.Volume,
	folder: Instance,
	scroll: ScrollingFrame
): () -> ()
	local span = SettingsConfig.VolumeMax - SettingsConfig.VolumeMin
	local value = volume.default
	local lastSent = volume.default
	local lastSentAt = 0
	local dragging = false

	local function show(newValue: number, instant: boolean?)
		value = newValue
		setRow(row, (newValue - SettingsConfig.VolumeMin) / span, `{newValue}%`, instant)
	end

	local function send(force: boolean)
		local now = os.clock()
		if value == lastSent or (not force and now - lastSentAt < SettingsConfig.DragSendSeconds) then
			return
		end
		lastSent = value
		lastSentAt = now
		SetSettingValue:Fire({ key = volume.key, value = value })
	end

	local function setFromX(x: number)
		local bar = row.bar
		if not bar or bar.AbsoluteSize.X <= 0 then
			return
		end
		local fraction = math.clamp((x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X, 0, 1)
		show(SettingsConfig.ClampVolume(SettingsConfig.VolumeMin + fraction * span), dragging)
		send(false)
	end

	local function stopDrag()
		dragging = false
		scroll.ScrollingEnabled = true
		send(true)
	end

	show(value, true)
	watch(janitor, folder, volume.key, function(mirrored)
		if type(mirrored) ~= "number" then
			return
		end
		lastSent = mirrored
		if not dragging then
			show(mirrored)
		end
	end)

	local bar = row.bar
	if bar then
		-- On a gamepad the bar is selected like a button and the D-pad slides it; left and right stay on the bar.
		bar.Selectable = true
		bar.NextSelectionLeft = bar
		bar.NextSelectionRight = bar
		janitor:Add(UserInputService.InputBegan:Connect(function(input)
			local key = input.KeyCode
			if GuiService.SelectedObject ~= bar or (key ~= Enum.KeyCode.DPadLeft and key ~= Enum.KeyCode.DPadRight) then
				return
			end
			local step = if key == Enum.KeyCode.DPadRight then GAMEPAD_VOLUME_STEP else -GAMEPAD_VOLUME_STEP
			show(SettingsConfig.ClampVolume(value + step))
			send(true)
		end))
		janitor:Add(bar.InputBegan:Connect(function(input)
			if not isPress(input) then
				return
			end
			dragging = true
			-- Otherwise a touch drag along the bar also scrolls the list underneath it.
			scroll.ScrollingEnabled = false
			setFromX(input.Position.X)
		end))
		janitor:Add(UserInputService.InputChanged:Connect(function(input)
			if not dragging then
				return
			end
			local kind = input.UserInputType
			if kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch then
				setFromX(input.Position.X)
			end
		end))
		janitor:Add(UserInputService.InputEnded:Connect(function(input)
			if dragging and isPress(input) then
				stopDrag()
			end
		end))
	end

	return function()
		show(volume.default)
		send(true)
	end
end

local function bindToggle(janitor: any, row: Row, setting: SettingsConfig.Setting, folder: Instance): () -> ()
	local value = setting.default
	local lastPress = 0
	local toggle = row.toggle
	local onState = guiChild(toggle, "toggle_on")
	local offState = guiChild(toggle, "toggle_off")
	if toggle then
		toggle.Visible = true
		if row.bar then
			row.bar.Visible = false
		end
		if row.percent then
			row.percent.Visible = false
		end
	end

	local function show(newValue: boolean)
		value = newValue
		if toggle then
			if onState then
				onState.Visible = newValue
			end
			if offState then
				offState.Visible = not newValue
			end
			return
		end
		setRow(row, if newValue then 1 else 0, if newValue then "ON" else "OFF")
		if row.percent then
			row.percent.TextTransparency = if newValue then 0 else OFF_TEXT_FADE
		end
	end

	local function set(newValue: boolean)
		show(newValue)
		if toggle then
			UiMotion.Pop(toggle, TOGGLE_POP)
		end
		ToggleSetting:Fire({ setting = setting.key, value = newValue })
	end

	local function press()
		local now = os.clock()
		if now - lastPress < TOGGLE_DEBOUNCE then
			return
		end
		lastPress = now
		set(not value)
	end

	show(ClientSettings.Get(setting.key))
	watch(janitor, folder, setting.key, function(mirrored)
		if type(mirrored) == "boolean" then
			show(mirrored)
		end
	end)
	onClick(janitor, row.frame, press)
	onClick(janitor, toggle, press)
	UiMotion.Hoverable(row.frame, ROW_HOVER, ROW_PRESS)

	return function()
		if value ~= setting.default then
			set(setting.default)
		end
	end
end

-- A plain text row: the wide `setting_value` label replaces the bar and percentage when the row has one.
local function showInfo(row: Row, text: string)
	if row.bar then
		row.bar.Visible = false
	end
	local value = row.value
	if value then
		value.Text = text
		value.Visible = true
		if row.percent then
			row.percent.Visible = false
		end
	elseif row.percent then
		row.percent.Text = text
	end
end

local function bindLevel(janitor: any, playerData: Instance, show: (level: number, into: number, need: number) -> ())
	show(1, 0, PlayerLevel.Cost(1))
	watch(janitor, playerData, "Xp", function(xp)
		if type(xp) == "number" then
			show(PlayerLevel.FromXp(xp))
		end
	end)
end

local function setLabel(parent: Instance, name: string, text: string)
	local label = parent:FindFirstChild(name, true)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

-- Returns whether the card carries its own XP bar, so the separate level row can be skipped.
local function bindProfile(janitor: any, card: GuiObject, playerData: Instance): boolean
	setLabel(card, "player_text", string.upper(player.DisplayName))
	setLabel(card, "handle_text", `@{player.Name}`)
	local icon = card:FindFirstChild("player_icon", true)
	if icon and icon:IsA("ImageLabel") then
		task.spawn(function()
			local ok, image = pcall(function()
				return Players:GetUserThumbnailAsync(
					player.UserId,
					Enum.ThumbnailType.HeadShot,
					Enum.ThumbnailSize.Size150x150
				)
			end)
			if ok and icon.Parent then
				icon.Image = image
			end
		end)
	end
	local bar = card:FindFirstChild(BAR_NAME)
	local mask = ensureMask(bar and bar:FindFirstChild("BarMoving"))
	bindLevel(janitor, playerData, function(level, into, need)
		setLabel(card, "level_text", tostring(level))
		setLabel(card, "xp_text", `{Format.Comma(into)} / {Format.Comma(need)} XP`)
		if mask then
			UiMotion.Fill(mask, Vector2.new((if need > 0 then into / need else 1) - MASK_EDGE, 0), FILL_SECONDS)
		end
	end)
	return mask ~= nil
end

local function bindStats(janitor: any, addFrame: AddFrame, rowTemplate: GuiObject)
	local cells: { { title: TextLabel?, value: TextLabel? } } = {}
	for first = 1, #ACCOUNT_STATS, 2 do
		local row = addFrame("Account", rowTemplate)
		local slots = {}
		for _, item in row:GetChildren() do
			if item.Name == "stat_cell" and item:IsA("GuiObject") then
				table.insert(slots, item)
			end
		end
		table.sort(slots, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		for offset, slot in slots do
			local stat = ACCOUNT_STATS[first + offset - 1]
			slot.Visible = stat ~= nil
			if stat then
				local title, value = textChild(slot, "stat_title"), textChild(slot, "stat_value")
				if title then
					title.Text = string.upper(stat.title)
				end
				if value then
					value.Text = "-"
				end
				local icon = slot:FindFirstChild("stat_icon")
				if icon and icon:IsA("ImageLabel") then
					icon.Image = stat.icon
				end
				cells[first + offset - 1] = { title = title, value = value }
			end
		end
	end
	janitor:Add(PlayerStats.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.stats) ~= "table" then
			return
		end
		local snapshot: StatSnapshot = {
			stats = data.stats,
			topWeapons = if type(data.topWeapons) == "table" then data.topWeapons else {},
			tank = data.tank,
		}
		for index, stat in ACCOUNT_STATS do
			local cell = cells[index]
			if cell and cell.value then
				cell.value.Text = stat.read(snapshot)
			end
		end
	end), "Disconnect")
	RequestPlayerStats:Fire({})
end

local function bindAccount(
	janitor: any,
	addRow: AddRow,
	addFrame: AddFrame,
	profileTemplate: GuiObject?,
	statsTemplate: GuiObject?,
	playerData: Instance
)
	local cardHasLevel = false
	if profileTemplate then
		cardHasLevel = bindProfile(janitor, addFrame("Account", profileTemplate), playerData)
	else
		showInfo(addRow("Account", player.DisplayName), `@{player.Name}`)
	end
	if statsTemplate then
		bindStats(janitor, addFrame, statsTemplate)
	end
	if not cardHasLevel then
		local levelRow = addRow("Account", "Level")
		bindLevel(janitor, playerData, function(level, into, need)
			setRow(levelRow, if need > 0 then into / need else 1, `LV {level}`)
		end)
	end
	showInfo(addRow("Account", "User ID"), tostring(player.UserId))
end

local function findTemplate(scroll: ScrollingFrame, name: string): GuiObject?
	for _, child in scroll:GetChildren() do
		if child.Name == name and child:IsA("GuiObject") then
			return child
		end
	end
	return nil
end

local function bindTabs(
	background: Instance,
	scroll: ScrollingFrame,
	tabRows: { [TabId]: { GuiObject } },
	resets: { [TabId]: { () -> () } }
)
	local buttonsFrame = background:FindFirstChild("buttons_frame")
	local resetHolder = guiChild(background, "button_background")
	local resetButton = resetHolder and resetHolder:FindFirstChild("reset_button")
	local tabButtons: { [TabId]: GuiObject } = {}
	local baseColors: { [GuiObject]: Color3 } = {}
	local baseImages: { [GuiObject]: string } = {}
	local activeImage = if buttonsFrame then buttonsFrame:GetAttribute(ACTIVE_TAB_ATTRIBUTE) else nil
	local listSize = scroll.Size
	local fullListSize = UDim2.new(listSize.X.Scale, listSize.X.Offset, FULL_LIST_BOTTOM - scroll.Position.Y.Scale, 0)

	local tabScales: { [GuiObject]: UIScale } = {}

	local function selectTab(tab: TabId)
		currentTab = tab
		for id, frames in tabRows do
			for _, frame in frames do
				frame.Visible = id == tab and (frame:GetAttribute(GAMEPAD_ONLY_ATTRIBUTE) ~= true or InputMode.IsGamepad())
			end
		end
		for id, button in tabButtons do
			local active = id == tab
			local base = baseColors[button]
			local info = TweenInfo.new(TAB_SECONDS, Enum.EasingStyle.Quad)
			local baseImage = baseImages[button]
			local outline = button:FindFirstChild(ACTIVE_OUTLINE_NAME)
			if outline and outline:IsA("UIStroke") then
				outline.Enabled = active
			end
			if type(activeImage) == "string" and baseImage then
				(button :: any).Image = if active then activeImage else baseImage
				if base then
					(button :: any).ImageColor3 = base
				end
			elseif base then
				local color = if active then base else base:Lerp(Color3.new(), INACTIVE_TAB_DARKEN)
				TweenService:Create(button, info, { ImageColor3 = color }):Play()
			end
			local scale = tabScales[button]
			if scale then
				TweenService:Create(scale, info, { Scale = if active then 1 else INACTIVE_TAB_SCALE }):Play()
			end
		end
		if resetHolder then
			local hasReset = #resets[tab] > 0
			resetHolder.Visible = hasReset
			local leaving = leaveHolder ~= nil and leaveHolder.Visible
			scroll.Size = if hasReset or leaving then listSize else fullListSize
		end
		scroll.CanvasPosition = Vector2.zero
		UiMotion.Stagger(tabRows[tab])
	end
	showTab = selectTab

	for _, tab in TABS do
		local button = guiChild(buttonsFrame, tab.button)
		if button then
			tabButtons[tab.id] = button
			if button:IsA("ImageButton") or button:IsA("ImageLabel") then
				baseColors[button] = (button :: any).ImageColor3
				baseImages[button] = (button :: any).Image
			end
			local scale = button:FindFirstChildOfClass("UIScale")
			if not scale then
				local created = Instance.new("UIScale")
				created.Name = "Tab"
				created.Parent = button
				uiJanitor:Add(created)
				scale = created
			end
			tabScales[button] = scale :: UIScale
			onClick(uiJanitor, button, function()
				selectTab(tab.id)
			end)
		end
	end

	onClick(uiJanitor, resetButton, function()
		for _, reset in resets[currentTab] do
			reset()
		end
	end)

	selectTab(currentTab)
end

-- AutomaticCanvasSize ignores rows sized by UIAspectRatioConstraint, so the canvas follows the layout instead.
local function fitCanvas(janitor: any, scroll: ScrollingFrame)
	local layout = scroll:FindFirstChildWhichIsA("UIListLayout")
	if not layout then
		return
	end
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.None
	local function fit()
		scroll.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y)
	end
	janitor:Add(layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit))
	fit()
end

local function bind(gui: Instance, playerData: Instance, settingsFolder: Instance)
	uiJanitor:Cleanup()
	panelRoot = nil

	local panel = guiChild(gui, PANEL_NAME)
	local background = guiChild(panel, "background")
	local found = background and background:FindFirstChild("settings_scroll")
	if not panel or not background or not found or not found:IsA("ScrollingFrame") then
		log:WarnOnce(
			"settings_scroll",
			"%s/%s/background/settings_scroll is missing; the settings panel has no rows",
			GUI_NAME,
			PANEL_NAME
		)
		return
	end
	local scroll = found :: ScrollingFrame
	local authored = findTemplate(scroll, ROW_NAME)
	if not authored then
		log:WarnOnce(
			ROW_NAME,
			"%s/%s/background/settings_scroll has no %s template; the settings panel has no rows",
			GUI_NAME,
			PANEL_NAME,
			ROW_NAME
		)
		return
	end
	local authoredToggle = findTemplate(scroll, TOGGLE_ROW_NAME)
	local authoredProfile = findTemplate(scroll, PROFILE_ROW_NAME)
	local authoredStats = findTemplate(scroll, STATS_ROW_NAME)
	local authoredControls = findTemplate(scroll, CONTROLS_ROW_NAME)

	local template = authored:Clone()
	uiJanitor:Add(template)
	local toggleTemplate = if authoredToggle then authoredToggle:Clone() else nil
	if toggleTemplate then
		uiJanitor:Add(toggleTemplate)
	end
	local profileTemplate = if authoredProfile then authoredProfile:Clone() else nil
	if profileTemplate then
		uiJanitor:Add(profileTemplate)
	end
	local statsTemplate = if authoredStats then authoredStats:Clone() else nil
	if statsTemplate then
		uiJanitor:Add(statsTemplate)
	end
	local controlsTemplate = if authoredControls then authoredControls:Clone() else nil
	if controlsTemplate then
		uiJanitor:Add(controlsTemplate)
	end
	for _, child in scroll:GetChildren() do
		local name = child.Name
		if
			name == ROW_NAME
			or name == TOGGLE_ROW_NAME
			or name == PROFILE_ROW_NAME
			or name == STATS_ROW_NAME
			or name == CONTROLS_ROW_NAME
		then
			child:Destroy()
		end
	end

	local tabRows: { [TabId]: { GuiObject } } = { Audio = {}, Game = {}, Account = {} }
	local audioResets: { () -> () } = {}
	local gameResets: { () -> () } = {}
	local resets: { [TabId]: { () -> () } } = { Audio = audioResets, Game = gameResets, Account = {} }
	local order = 0
	local function addRow(tab: TabId, title: string, rowTemplate: GuiObject?): Row
		order += 1
		local row = makeRow(uiJanitor, rowTemplate or template, scroll, order, title)
		table.insert(tabRows[tab], row.frame)
		return row
	end
	local function addFrame(tab: TabId, frameTemplate: GuiObject): GuiObject
		order += 1
		local frame = frameTemplate:Clone()
		frame.LayoutOrder = order
		frame.Parent = scroll
		uiJanitor:Add(frame)
		table.insert(tabRows[tab], frame)
		return frame
	end

	for _, volume in SettingsConfig.Volumes do
		table.insert(audioResets, bindVolume(uiJanitor, addRow("Audio", volume.name), volume, settingsFolder, scroll))
	end
	for _, setting in SettingsConfig.Settings do
		local row = addRow("Game", setting.name, toggleTemplate)
		table.insert(gameResets, bindToggle(uiJanitor, row, setting, settingsFolder))
	end
	if controlsTemplate then
		addFrame("Game", controlsTemplate)
	end
	bindAccount(uiJanitor, addRow, addFrame, profileTemplate, statsTemplate, playerData)
	bindTabs(background, scroll, tabRows, resets)
	uiJanitor:Add(InputMode.Changed:Connect(function()
		if panel.Visible and showTab then
			showTab(currentTab)
		end
	end), "Disconnect")
	fitCanvas(uiJanitor, scroll)

	onClick(uiJanitor, background:FindFirstChild("close"), function()
		LobbyPanels.Close(PANEL_NAME)
	end)
	leaveHolder = guiChild(background, LEAVE_HOLDER_NAME)
	onClick(uiJanitor, leaveHolder and leaveHolder:FindFirstChild(LEAVE_BUTTON_NAME), function()
		LobbyPanels.Close(PANEL_NAME)
		local hud = Loader.ArenaHudController
		if hud then
			hud:ConfirmLeave()
		end
	end)

	panel.Visible = LobbyPanels.Current() == PANEL_NAME
	panelRoot = panel
end

local function setOpen(open: boolean)
	local panel = panelRoot
	if not panel then
		return
	end
	local gui = panel:FindFirstAncestorWhichIsA("ScreenGui")
	if open and gui then
		gui.Enabled = true
	end
	panel.Visible = open
	if open then
		RequestPlayerStats:Fire({})
	end
	if open and leaveHolder then
		leaveHolder.Visible = player:GetAttribute(IN_MATCH_ATTRIBUTE) == true
	end
	if open and showTab then
		showTab(currentTab)
	end
end

function SettingsController:Open()
	LobbyPanels.Open(PANEL_NAME)
end

function SettingsController:Close()
	LobbyPanels.Close(PANEL_NAME)
end

function SettingsController:Init() end

function SettingsController:Start()
	for key, apply in appliers do
		ClientSettings.Observe(key, apply)
	end

	LobbyPanels.Register(PANEL_NAME, {
		root = function()
			return panelRoot
		end,
		open = function()
			setOpen(true)
		end,
		close = function()
			setOpen(false)
		end,
		tabs = function(step: number)
			local ids = {}
			for _, tab in TABS do
				table.insert(ids, tab.id)
			end
			local show = showTab
			local nextTab: any = LobbyPanels.Step(ids, currentTab, step)
			if show and nextTab ~= currentTab then
				show(nextTab)
			end
		end,
	})

	ClientReady.BindPlayerData(function(playerData)
		local settingsFolder = playerData:WaitForChild("Settings", 10)
		if not settingsFolder then
			log:Warn("PlayerData.Settings did not replicate within 10s; saved settings are not applied")
			return
		end
		local playerGui = player:WaitForChild("PlayerGui")
		local function onGui(child: Instance)
			if child.Name == GUI_NAME then
				bind(child, playerData, settingsFolder)
			end
		end
		playerGui.ChildAdded:Connect(onGui)
		local existing = playerGui:FindFirstChild(GUI_NAME)
		if existing then
			onGui(existing)
		end
	end)
end

return SettingsController
