--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local ClientSettings = require(ReplicatedStorage.Shared.Util.ClientSettings)
local SettingsConfig = require(ReplicatedStorage.Shared.Config.SettingsConfig)
local StickerConfig = require(ReplicatedStorage.Shared.Config.StickerConfig)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local ArenaContext = require(script.Parent:WaitForChild("View"):WaitForChild("ArenaContext"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local SendSticker = Packet("SendSticker")
local StickerShown = Packet("StickerShown")
local RoundState = Packet("RoundState")

local GUI_NAME = "MatchStickers"
local ROOT_NAME = "Stickers"
local HUD_PATH = { "HUD_1", "Container_Bottom", "Battle_HUD", "icon_button" }
local WAIT_SECONDS = 10
local PANEL_POP_SECONDS = 0.25
local BUTTON_POP_FROM = 0.5
local BUTTON_POP_STAGGER = 0.03
local POP = StickerConfig.Pop

type Button = { button: GuiButton, icon: ImageLabel? }

local StickerController = {}

local janitor = Janitor.new()
local pops = Janitor.new()
local root: GuiObject? = nil
local panelScale: UIScale? = nil
local volumeButton: GuiButton? = nil
local buttons: { Button } = {}
local images: { [string]: string } = {}
local sounds: { [string]: string? } = {}
local inMatch = false
local closing = false
local muted = false
local readyAt = 0

local function waitPath(start: Instance, path: { string }): Instance?
	local node: Instance? = start
	for _, name in path do
		node = if node then node:WaitForChild(name, WAIT_SECONDS) else nil
	end
	return node
end

local function setDimmed(dimmed: boolean)
	local transparency = if dimmed then POP.DimTransparency else 0
	for _, entry in buttons do
		entry.button.Active = not dimmed
		entry.button.AutoButtonColor = not dimmed
		if entry.icon then
			entry.icon.ImageTransparency = transparency
		end
	end
end

local function paintVolume()
	local button = volumeButton
	if button and button:IsA("ImageButton") then
		button.ImageTransparency = if muted then POP.DimTransparency else 0
	end
end

function StickerController:IsOpen(): boolean
	return root ~= nil and root.Visible
end

function StickerController:Close()
	local frame = root
	if frame and frame.Visible and not closing then
		closing = true
		UiMotion.Close(frame, function()
			closing = false
			frame.Visible = false
		end)
	end
end

function StickerController:Open()
	local frame = root
	if not frame or not inMatch or (frame.Visible and not closing) then
		return
	end
	closing = false
	frame.Visible = true
	if panelScale then
		panelScale.Scale = 0.85
		UiTheme.Tween(panelScale, PANEL_POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	for index, entry in buttons do
		local pop = entry.button:FindFirstChild("Pop") :: UIScale?
		if not pop then
			pop = UiTheme.New("UIScale", { Name = "Pop" }, entry.button)
		end
		local scale = pop :: UIScale
		scale.Scale = BUTTON_POP_FROM
		task.delay(index * BUTTON_POP_STAGGER, function()
			UiTheme.Tween(scale, PANEL_POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		end)
	end
end

function StickerController:Toggle()
	if self:IsOpen() and not closing then
		self:Close()
	else
		self:Open()
	end
end

local function send(id: string)
	local now = os.clock()
	if not inMatch or now < readyAt then
		return
	end
	readyAt = now + StickerConfig.Cooldown
	SendSticker:Fire({ id = id })
	StickerController:Close()
	setDimmed(true)
	task.delay(StickerConfig.Cooldown, function()
		if os.clock() >= readyAt then
			setDimmed(false)
		end
	end)
end

local function buildGrid(scrolling: ScrollingFrame): boolean
	local rowTemplate = scrolling:FindFirstChild("stickers_row")
	local buttonTemplate = rowTemplate and rowTemplate:FindFirstChild("sticker_button")
	if not rowTemplate or not rowTemplate:IsA("GuiObject") then
		warn(`[StickerController] {GUI_NAME} has no stickers_row to copy`)
		return false
	end
	if not buttonTemplate or not buttonTemplate:IsA("GuiButton") then
		warn(`[StickerController] {GUI_NAME} has no sticker_button to copy`)
		return false
	end
	local perRow = 0
	for _, child in rowTemplate:GetChildren() do
		if child.Name == "sticker_button" then
			perRow += 1
		end
	end
	local rowCopy = rowTemplate:Clone()
	local buttonCopy = buttonTemplate:Clone()
	for _, child in rowCopy:GetChildren() do
		if child.Name == "sticker_button" then
			child:Destroy()
		end
	end
	for _, child in scrolling:GetChildren() do
		if child.Name == "stickers_row" then
			child:Destroy()
		end
	end

	local row: GuiObject? = nil
	for index, sticker in StickerConfig.List do
		local slot = (index - 1) % perRow
		if slot == 0 or not row then
			local newRow = rowCopy:Clone()
			newRow.LayoutOrder = (index - 1) // perRow + 1
			newRow.Parent = scrolling
			row = newRow
		end
		local button = buttonCopy:Clone()
		button.Name = sticker.id
		button.LayoutOrder = slot + 1
		local icon = button:FindFirstChild("sticker_icon")
		local iconLabel = if icon and icon:IsA("ImageLabel") then icon else nil
		if iconLabel then
			iconLabel.Image = sticker.image
		end
		-- The authored button ships with Active off, which stops Activated from firing.
		button.Active = true
		button.Parent = row
		table.insert(buttons, { button = button, icon = iconLabel })
		janitor:Add(button.Activated:Connect(function()
			send(sticker.id)
		end), "Disconnect")
	end
	rowCopy:Destroy()
	buttonCopy:Destroy()
	return true
end

local function connectButton(parent: Instance, name: string, callback: () -> ()): GuiButton?
	local found = parent:FindFirstChild(name)
	if not found or not found:IsA("GuiButton") then
		return nil
	end
	janitor:Add(found.Activated:Connect(callback), "Disconnect")
	return found
end

local function bind(): boolean
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("stickers_background")
	local scrolling = background and background:FindFirstChild("stickers_scrolling")
	if not frame or not frame:IsA("GuiObject") or not background or not scrolling or not scrolling:IsA("ScrollingFrame") then
		warn(`[StickerController] {GUI_NAME}/{ROOT_NAME} is missing a part`)
		return false
	end
	frame.Visible = false
	root = frame
	if not buildGrid(scrolling) then
		return false
	end
	panelScale = UiTheme.New("UIScale", { Name = "Pop" }, frame)

	local function close()
		StickerController:Close()
	end
	connectButton(background, "close", close)
	connectButton(frame, "stickers_button", function()
		StickerController:Toggle()
	end)
	volumeButton = connectButton(background, "volume_button", function()
		muted = not muted
		paintVolume()
	end)
	paintVolume()
	return true
end

local function bindHudButton()
	local found = waitPath(ClientReady.WaitForGui("MatchHud"), HUD_PATH)
	if not found or not found:IsA("GuiButton") then
		warn("[StickerController] MatchHud sticker icon_button not found")
		return
	end
	janitor:Add(found.Activated:Connect(function()
		StickerController:Toggle()
	end), "Disconnect")
end

local function emojiVolume(): number
	local data = Players.LocalPlayer:FindFirstChild("PlayerData")
	local settings = data and data:FindFirstChild("Settings")
	local value = settings and settings:FindFirstChild("EmojiVolume")
	local raw = if value and value:IsA("NumberValue") then value.Value else nil
	return POP.Volume * SettingsConfig.VolumeFraction("EmojiVolume", raw)
end

local function showSticker(data: any)
	if type(data) ~= "table" or type(data.userId) ~= "number" or type(data.id) ~= "string" then
		return
	end
	if not ClientSettings.Get("Stickers") then
		return
	end
	local image = images[data.id]
	local tank = ArenaContext.tanks[data.userId]
	local model = if tank then tank.model else nil
	local hull = if model then model.hull else nil
	if not image or not hull or not hull.Parent then
		return
	end

	local gui = UiTheme.New("BillboardGui", {
		Name = "StickerPop",
		Size = UDim2.fromOffset(POP.Size, POP.Size),
		StudsOffset = Vector3.new(0, POP.StudsOffsetY, 0),
		AlwaysOnTop = true,
		LightInfluence = 0,
		Adornee = hull,
	}) :: BillboardGui
	local label = UiTheme.New("ImageLabel", {
		Name = "Sticker",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		ScaleType = Enum.ScaleType.Fit,
		Image = image,
	}, gui) :: ImageLabel
	local scale = UiTheme.New("UIScale", { Scale = 0 }, label) :: UIScale
	gui.Parent = hull
	pops:Add(gui, "Destroy", data.userId)

	UiTheme.Tween(scale, POP.PopSeconds, { Scale = 1 }, Enum.EasingStyle.Back)
	UiTheme.Tween(gui, StickerConfig.ShowSeconds, {
		StudsOffset = Vector3.new(0, POP.StudsOffsetY + POP.FloatStuds, 0),
	}, Enum.EasingStyle.Sine)
	task.delay(math.max(0, StickerConfig.ShowSeconds - POP.FadeSeconds), function()
		if gui.Parent then
			UiTheme.Tween(label, POP.FadeSeconds, { ImageTransparency = 1 })
		end
	end)
	task.delay(StickerConfig.ShowSeconds, function()
		if pops:Get(data.userId) == gui then
			pops:Remove(data.userId)
		end
	end)
	if not muted then
		Sfx.Play(sounds[data.id] or POP.Sound, emojiVolume())
	end
end

function StickerController:Init()
	for _, sticker in StickerConfig.List do
		images[sticker.id] = sticker.image
		sounds[sticker.id] = sticker.sound
	end
end

function StickerController:Start()
	janitor:Add(pops, "Destroy")
	janitor:Add(StickerShown.OnClientEvent:Connect(showSticker), "Disconnect")
	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		local status = RoundView.StatusOf(data, Players.LocalPlayer.UserId)
		local active = data.phase == "Countdown" or data.phase == "Active"
		inMatch = active and status ~= nil and status ~= "Left"
		if not inMatch then
			self:Close()
		end
		if not active then
			pops:Cleanup()
		end
	end), "Disconnect")

	task.spawn(bindHudButton)
	bind()
end

return StickerController
