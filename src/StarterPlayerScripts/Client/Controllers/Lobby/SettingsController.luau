--!strict
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local ClientSettings = require(ReplicatedStorage.Shared.Util.ClientSettings)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)
local SettingsConfig = require(ReplicatedStorage.Shared.Config.SettingsConfig)
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local ToggleSetting = Packet("ToggleSetting", Packet.Any)
local SetSettingValue = Packet("SetSettingValue", Packet.Any)

local GUI_NAME = "LobbySettings"
local PANEL_NAME = "Settings"
local ROW_NAME = "setting_frame"
-- The authored instance name really contains a slash, so it is looked up whole, not as a path.
local BAR_NAME = "ProgressBar/barbkg"
local MASK_EDGE = 0.496
local INACTIVE_TAB_DARKEN = 0.35
local INACTIVE_TAB_SCALE = 0.92
local TAB_SECONDS = 0.18
local FILL_SECONDS = 0.22
local ROW_HOVER = 1.02
local ROW_PRESS = 0.97

type TabId = "Audio" | "Game" | "Account"
type Row = {
	frame: GuiObject,
	percent: TextLabel?,
	bar: GuiObject?,
	mask: UIGradient?,
}
type AddRow = (tab: TabId, title: string) -> Row

local TABS: { { id: TabId, button: string } } = {
	{ id = "Audio", button = "first_button" },
	{ id = "Game", button = "second_button" },
	{ id = "Account", button = "third_Button" },
}

local player = Players.LocalPlayer

local SettingsController = {}

local postEffectDefaults: { [Instance]: boolean } = {}
local uiJanitor = Janitor.new()
local panelRoot: GuiObject? = nil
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
		nameLabel.Text = title
	end
	frame.Parent = scroll
	janitor:Add(frame)
	return {
		frame = frame,
		percent = textChild(frame, "setting_percentage"),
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

	local function show(newValue: boolean)
		value = newValue
		setRow(row, if newValue then 1 else 0, if newValue then "ON" else "OFF")
	end

	local function set(newValue: boolean)
		show(newValue)
		ToggleSetting:Fire({ setting = setting.key, value = newValue })
	end

	show(ClientSettings.Get(setting.key))
	watch(janitor, folder, setting.key, function(mirrored)
		if type(mirrored) == "boolean" then
			show(mirrored)
		end
	end)
	onClick(janitor, row.frame, function()
		set(not value)
	end)
	UiMotion.Hoverable(row.frame, ROW_HOVER, ROW_PRESS)

	return function()
		if value ~= setting.default then
			set(setting.default)
		end
	end
end

local function bindAccount(janitor: any, addRow: AddRow, playerData: Instance)
	local levelRow = addRow("Account", "Level")
	setRow(levelRow, 0, "Lv 1")
	watch(janitor, playerData, "Xp", function(xp)
		if type(xp) ~= "number" then
			return
		end
		local level, into, need = PlayerLevel.FromXp(xp)
		setRow(levelRow, if need > 0 then into / need else 1, `Lv {level}`)
	end)

	local infoRows = {
		addRow("Account", player.DisplayName),
		addRow("Account", "User ID"),
	}
	setRow(infoRows[1], 0, `@{player.Name}`)
	setRow(infoRows[2], 0, tostring(player.UserId))
	for _, row in infoRows do
		if row.bar then
			row.bar.Visible = false
		end
	end
end

local function findTemplate(scroll: ScrollingFrame): GuiObject?
	for _, child in scroll:GetChildren() do
		if child.Name == ROW_NAME and child:IsA("GuiObject") then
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

	local tabScales: { [GuiObject]: UIScale } = {}

	local function selectTab(tab: TabId)
		currentTab = tab
		for id, frames in tabRows do
			for _, frame in frames do
				frame.Visible = id == tab
			end
		end
		for id, button in tabButtons do
			local active = id == tab
			local base = baseColors[button]
			local info = TweenInfo.new(TAB_SECONDS, Enum.EasingStyle.Quad)
			if base then
				local color = if active then base else base:Lerp(Color3.new(), INACTIVE_TAB_DARKEN)
				TweenService:Create(button, info, { ImageColor3 = color }):Play()
			end
			local scale = tabScales[button]
			if scale then
				TweenService:Create(scale, info, { Scale = if active then 1 else INACTIVE_TAB_SCALE }):Play()
			end
		end
		if resetHolder then
			resetHolder.Visible = #resets[tab] > 0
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

local function bind(gui: Instance, playerData: Instance, settingsFolder: Instance)
	uiJanitor:Cleanup()
	panelRoot = nil

	local panel = guiChild(gui, PANEL_NAME)
	local background = guiChild(panel, "background")
	local found = background and background:FindFirstChild("settings_scroll")
	if not panel or not background or not found or not found:IsA("ScrollingFrame") then
		warn("[SettingsController] LobbySettings is missing Settings/background/settings_scroll")
		return
	end
	local scroll = found :: ScrollingFrame
	local authored = findTemplate(scroll)
	if not authored then
		warn("[SettingsController] settings_scroll has no setting_frame row template")
		return
	end

	local template = authored:Clone()
	uiJanitor:Add(template)
	for _, child in scroll:GetChildren() do
		if child.Name == ROW_NAME then
			child:Destroy()
		end
	end

	local tabRows: { [TabId]: { GuiObject } } = { Audio = {}, Game = {}, Account = {} }
	local resets: { [TabId]: { () -> () } } = { Audio = {}, Game = {}, Account = {} }
	local order = 0
	local function addRow(tab: TabId, title: string): Row
		order += 1
		local row = makeRow(uiJanitor, template, scroll, order, title)
		table.insert(tabRows[tab], row.frame)
		return row
	end

	for _, volume in SettingsConfig.Volumes do
		table.insert(resets.Audio, bindVolume(uiJanitor, addRow("Audio", volume.name), volume, settingsFolder, scroll))
	end
	for _, setting in SettingsConfig.Settings do
		table.insert(resets.Game, bindToggle(uiJanitor, addRow("Game", setting.name), setting, settingsFolder))
	end
	bindAccount(uiJanitor, addRow, playerData)
	bindTabs(background, scroll, tabRows, resets)

	onClick(uiJanitor, background:FindFirstChild("close"), function()
		LobbyPanels.Close(PANEL_NAME)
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
	})

	ClientReady.BindPlayerData(function(playerData)
		local settingsFolder = playerData:WaitForChild("Settings", 10)
		if not settingsFolder then
			warn("[SettingsController] PlayerData.Settings never replicated")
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
