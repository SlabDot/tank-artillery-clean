--!strict
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local ClientSettings = require("@game/ReplicatedStorage/Shared/Util/Data/ClientSettings")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local SettingsConfig = require("@game/ReplicatedStorage/Shared/Config/Core/SettingsConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local ArenaScale = require("../Fx/ArenaScale")
local ArenaContext = require("../View/ArenaContext")
local HudFx = require("../Hud/HudFx")
local UiMotion = require("../../Core/Ui/UiMotion")
local InputMode = require("../../Core/System/InputMode")

local SendSticker = Packet("SendSticker")
local StickerShown = Packet("StickerShown")
local RoundState = Packet("RoundState")
local TurnState = Packet("TurnState")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")

local GUI_NAME = "MatchStickers"
local ROOT_NAME = "Stickers"
local PANEL_NAME = "panel"
local GRID_NAME = "grid"
local ROW_NAME = "row"
local STICKER_NAME = "sticker"
local ICON_NAME = "icon"
local HUD_PATH = { "HUD_1", "Button_Container", "icon_button" }
-- The battle dock (and its emote button) hides once the player's tank is destroyed; the spectate strip has its own.
local SPECTATE_PATH = { "HUD_1", "spectate" }
local SPECTATE_BUTTON = "emote_button"
local WAIT_SECONDS = 10
local PANEL_POP_SECONDS = 0.25
local BUTTON_POP_FROM = 0.5
local BUTTON_POP_STAGGER = 0.03
local HOVER_SECONDS = 0.15
local HOVER_SCALE = 1.08
local PRESS_SCALE = 0.92
local HOVER_LIGHTEN = 0.18
local ICON_HOVER_SCALE = 1.18
local ICON_HOVER_TILT = -8
local ICON_SEND_SCALE = 1.4
local VFX_ASSETS = "Assets"
local VFX_FOLDER = "Emojis"
-- The authored emoji particle is this many studs wide; the effect is scaled from it to POP.Size pixels (ScreenFit).
local VFX_EMOJI_STUDS = 3
local VFX_EMOJI_EMITTER = "em"
local POP = StickerConfig.Pop
-- An emote the player owns but has never opened the panel for: on their first turn of a match the emote button
-- breathes and a toast says how to send it, until they open the panel (which marks every new emote seen).
local NUDGE_TEXT = {
	Touch = "NEW EMOTE! Tap the emote button to send it",
	Gamepad = "NEW EMOTE! Press D-pad down to send it",
	Keyboard = "NEW EMOTE! Click the emote button or press T to send it",
}
local SEEN_KIND = "Sticker"
-- Set while the player is in the tutorial match, which has enough to teach already.
local FIRST_MATCH_ATTRIBUTE = "FirstMatchRound"

type Button = {
	button: GuiButton,
	icon: ImageLabel?,
	scale: UIScale,
	iconScale: UIScale?,
	color: Color3,
	hovered: boolean,
	pressed: boolean,
}

local StickerController = {}

local log = Log.new("StickerController")

local janitor = Janitor.new()
local pops = Janitor.new()
local gridJanitor = Janitor.new()
local root: GuiObject? = nil
local panelScale: UIScale? = nil
local buttons: { Button } = {}
local images: { [string]: string } = {}
local sounds: { [string]: string? } = {}
local effects: { [string]: string? } = {}
local inMatch = false
local hudButton: GuiButton? = nil
local nudge: Tween? = nil
local nudgedThisMatch = false
local closing = false
local readyAt = 0
local dimmed = false
-- The panel lists only the stickers this player has: the free ones, then whatever CosmeticsSnapshot says they own.
local owned: { [string]: boolean } = {}
for _, sticker in StickerConfig.List do
	owned[sticker.id] = sticker.free == true
end
type Templates = { scrolling: ScrollingFrame, row: GuiObject, button: GuiButton, perRow: number }
local templates: Templates? = nil

local function waitPath(start: Instance, path: { string }): Instance?
	local node: Instance? = start
	for _, name in path do
		node = if node then node:WaitForChild(name, WAIT_SECONDS) else nil
	end
	return node
end

local function settle(entry: Button)
	local target = if entry.pressed then PRESS_SCALE elseif entry.hovered then HOVER_SCALE else 1
	UiTheme.Tween(entry.scale, HOVER_SECONDS, { Scale = target }, Enum.EasingStyle.Back)
	local lit = entry.hovered and not entry.pressed
	UiTheme.Tween(entry.button, HOVER_SECONDS, {
		ImageColor3 = if lit then entry.color:Lerp(Color3.new(1, 1, 1), HOVER_LIGHTEN) else entry.color,
	})
	local icon = entry.icon
	if icon and entry.iconScale then
		UiTheme.Tween(entry.iconScale, HOVER_SECONDS, { Scale = if lit then ICON_HOVER_SCALE else 1 }, Enum.EasingStyle.Back)
		UiTheme.Tween(icon, HOVER_SECONDS, { Rotation = if lit then ICON_HOVER_TILT else 0 }, Enum.EasingStyle.Back)
	end
end

local function setDimmed(on: boolean)
	dimmed = on
	local transparency = if on then POP.DimTransparency else 0
	for _, entry in buttons do
		entry.button.Active = not on
		entry.hovered, entry.pressed = false, false
		settle(entry)
		if entry.icon then
			entry.icon.ImageTransparency = transparency
		end
	end
end

local function bindFeedback(entry: Button)
	local button = entry.button
	gridJanitor:Add(button.MouseEnter:Connect(function()
		if dimmed then
			return
		end
		entry.hovered = true
		Sfx.Play("UI_Hover")
		settle(entry)
	end), "Disconnect")
	gridJanitor:Add(button.MouseLeave:Connect(function()
		entry.hovered, entry.pressed = false, false
		settle(entry)
	end), "Disconnect")
	gridJanitor:Add(button.MouseButton1Down:Connect(function()
		if not dimmed then
			entry.pressed = true
			settle(entry)
		end
	end), "Disconnect")
	gridJanitor:Add(button.MouseButton1Up:Connect(function()
		entry.pressed = false
		settle(entry)
	end), "Disconnect")
end

local function bounceIcon(entry: Button)
	local iconScale = entry.iconScale
	if iconScale then
		iconScale.Scale = ICON_SEND_SCALE
		UiTheme.Tween(iconScale, PANEL_POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	end
end

local function stopNudge()
	if nudge then
		nudge:Cancel()
		nudge = nil
		local scale = hudButton and hudButton:FindFirstChildOfClass("UIScale")
		if scale then
			scale.Scale = 1
		end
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
	stopNudge()
	local seen = Loader.SeenController
	if seen then
		seen:MarkAll(SEEN_KIND)
	end
	if panelScale then
		panelScale.Scale = 0.85
		UiTheme.Tween(panelScale, PANEL_POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	for index, entry in buttons do
		entry.hovered, entry.pressed = false, false
		entry.scale.Scale = BUTTON_POP_FROM
		task.delay(index * BUTTON_POP_STAGGER, function()
			UiTheme.Tween(entry.scale, PANEL_POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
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

local function send(id: string, entry: Button)
	local now = os.clock()
	if not inMatch or now < readyAt then
		return
	end
	bounceIcon(entry)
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

local function fillGrid()
	local kit = templates
	if not kit then
		return
	end
	gridJanitor:Cleanup()
	table.clear(buttons)
	for _, child in kit.scrolling:GetChildren() do
		if child.Name == ROW_NAME then
			child:Destroy()
		end
	end
	local row: GuiObject? = nil
	local index = 0
	for _, sticker in StickerConfig.List do
		if not owned[sticker.id] then
			continue
		end
		index += 1
		local slot = (index - 1) % kit.perRow
		if slot == 0 or not row then
			local newRow = kit.row:Clone()
			newRow.LayoutOrder = (index - 1) // kit.perRow + 1
			newRow.Parent = kit.scrolling
			row = newRow
		end
		local button = kit.button:Clone()
		button.Name = sticker.id
		button.LayoutOrder = slot + 1
		local icon = button:FindFirstChild(ICON_NAME)
		local iconLabel = if icon and icon:IsA("ImageLabel") then icon else nil
		if iconLabel then
			IconArt.Apply(iconLabel, sticker.image)
			iconLabel.ImageTransparency = if dimmed then POP.DimTransparency else 0
		end
		-- The authored button ships with Active off, which stops Activated from firing.
		button.Active = not dimmed
		button.AutoButtonColor = false
		button.Parent = row
		local entry: Button = {
			button = button,
			icon = iconLabel,
			scale = UiTheme.New("UIScale", { Name = "Scale" }, button) :: UIScale,
			iconScale = if iconLabel then UiTheme.New("UIScale", { Name = "Scale" }, iconLabel) :: UIScale else nil,
			color = if button:IsA("ImageButton") then button.ImageColor3 else Color3.new(1, 1, 1),
			hovered = false,
			pressed = false,
		}
		table.insert(buttons, entry)
		bindFeedback(entry)
		gridJanitor:Add(button.Activated:Connect(function()
			send(sticker.id, entry)
		end), "Disconnect")
	end
end

local function buildGrid(scrolling: ScrollingFrame): boolean
	local rowTemplate = scrolling:FindFirstChild(ROW_NAME)
	local buttonTemplate = rowTemplate and rowTemplate:FindFirstChild(STICKER_NAME)
	if not rowTemplate or not rowTemplate:IsA("GuiObject") then
		log:WarnOnce(
			ROW_NAME,
			"%s/%s/%s/%s/%s template is missing; the emote panel is not available",
			GUI_NAME,
			ROOT_NAME,
			PANEL_NAME,
			GRID_NAME,
			ROW_NAME
		)
		return false
	end
	if not buttonTemplate or not buttonTemplate:IsA("GuiButton") then
		log:WarnOnce(
			STICKER_NAME,
			"%s/%s/%s/%s/%s/%s button template is missing; the emote panel is not available",
			GUI_NAME,
			ROOT_NAME,
			PANEL_NAME,
			GRID_NAME,
			ROW_NAME,
			STICKER_NAME
		)
		return false
	end
	local perRow = 0
	for _, child in rowTemplate:GetChildren() do
		if child.Name == STICKER_NAME then
			perRow += 1
		end
	end
	local rowCopy = rowTemplate:Clone()
	local buttonCopy = buttonTemplate:Clone()
	for _, child in rowCopy:GetChildren() do
		if child.Name == STICKER_NAME then
			child:Destroy()
		end
	end
	janitor:Add(rowCopy, "Destroy")
	janitor:Add(buttonCopy, "Destroy")
	templates = { scrolling = scrolling, row = rowCopy, button = buttonCopy, perRow = math.max(perRow, 1) }
	fillGrid()
	return true
end

local function onCosmetics(data: any)
	local rows = if type(data) == "table" then data.stickers else nil
	if type(rows) ~= "table" then
		return
	end
	local changed = false
	for _, entry in rows do
		if type(entry) == "table" and type(entry.id) == "string" and owned[entry.id] ~= nil then
			local has = entry.owned == true
			changed = changed or owned[entry.id] ~= has
			owned[entry.id] = has
		end
	end
	if changed then
		fillGrid()
	end
end

-- AutomaticCanvasSize ignores rows sized by UIAspectRatioConstraint, so the canvas follows the layout instead.
local function fitCanvas(scrolling: ScrollingFrame)
	local layout = scrolling:FindFirstChildWhichIsA("UIListLayout")
	if not layout then
		return
	end
	scrolling.AutomaticCanvasSize = Enum.AutomaticSize.None
	local function fit()
		scrolling.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y)
	end
	janitor:Add(layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit), "Disconnect")
	fit()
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
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild(PANEL_NAME)
	local scrolling = background and background:FindFirstChild(GRID_NAME)
	if not frame or not frame:IsA("GuiObject") or not background or not scrolling or not scrolling:IsA("ScrollingFrame") then
		log:WarnOnce(
			ROOT_NAME,
			"%s/%s/%s/%s (ScrollingFrame) is missing; the emote panel is not available",
			GUI_NAME,
			ROOT_NAME,
			PANEL_NAME,
			GRID_NAME
		)
		return false
	end
	frame.Visible = false
	root = frame
	if not buildGrid(scrolling) then
		return false
	end
	fitCanvas(scrolling)
	panelScale = UiTheme.New("UIScale", { Name = "Pop" }, frame)

	local function close()
		StickerController:Close()
	end
	connectButton(background, "close", close)
	return true
end

local function bindHudButton()
	local found = waitPath(ClientReady.WaitForGui("MatchHud"), HUD_PATH)
	if not found or not found:IsA("GuiButton") then
		log:WarnOnce(
			"icon_button",
			"MatchHud %s is missing; the HUD has no emote button",
			table.concat(HUD_PATH, "/")
		)
		return
	end
	hudButton = found
	janitor:Add(found.Activated:Connect(function()
		StickerController:Toggle()
	end), "Disconnect")
end

local function bindSpectateButton()
	local strip = waitPath(ClientReady.WaitForGui("MatchHud"), SPECTATE_PATH)
	local found = strip and strip:FindFirstChild(SPECTATE_BUTTON)
	if not found or not found:IsA("GuiButton") then
		log:WarnOnce(
			SPECTATE_BUTTON,
			"MatchHud %s/%s is missing; spectators open emotes with T or D-pad down",
			table.concat(SPECTATE_PATH, "/"),
			SPECTATE_BUTTON
		)
		return
	end
	HudFx.Hover(found)
	janitor:Add(found.Activated:Connect(function()
		StickerController:Toggle()
	end), "Disconnect")
end

-- Once per match, on the player's own turn, if they have an emote they have never opened the panel for.
local function maybeNudge()
	local seen = Loader.SeenController
	local button = hudButton
	if nudgedThisMatch or not inMatch or not button or not ArenaContext.CanAim() then
		return
	end
	if not seen or seen:Count(SEEN_KIND) == 0 or Players.LocalPlayer:GetAttribute(FIRST_MATCH_ATTRIBUTE) ~= nil then
		return
	end
	nudgedThisMatch = true
	nudge = UiMotion.Breathe(button)
	local notifications = Loader.NotificationController
	if notifications then
		local mode = InputMode.Get()
		notifications:Show(NUDGE_TEXT[mode] or NUDGE_TEXT.Keyboard, "info")
	end
end

local function emojiVolume(): number
	local data = Players.LocalPlayer:FindFirstChild("PlayerData")
	local settings = data and data:FindFirstChild("Settings")
	local value = settings and settings:FindFirstChild("EmojiVolume")
	local raw = if value and value:IsA("NumberValue") then value.Value else nil
	return POP.Volume * SettingsConfig.VolumeFraction("EmojiVolume", raw)
end

local function scaleSequence(sequence: NumberSequence, factor: number): NumberSequence
	local points = {}
	for _, point in sequence.Keypoints do
		table.insert(points, NumberSequenceKeypoint.new(point.Time, point.Value * factor, point.Envelope * factor))
	end
	return NumberSequence.new(points)
end

local function lowest(sequence: NumberSequence): number
	local low = math.huge
	for _, point in sequence.Keypoints do
		low = math.min(low, point.Value)
	end
	return low
end

-- Sizes and fades over one particle's whole life: pop past full size, settle, hold, then fade out.
local function popSize(size: number): NumberSequence
	local popAt = POP.PopSeconds / StickerConfig.ShowSeconds
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(popAt * 0.6, size * POP.Overshoot),
		NumberSequenceKeypoint.new(popAt, size),
		NumberSequenceKeypoint.new(1, size),
	})
end

local function popFade(opacity: number): NumberSequence
	local fadeAt = 1 - POP.FadeSeconds / StickerConfig.ShowSeconds
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, opacity),
		NumberSequenceKeypoint.new(fadeAt, opacity),
		NumberSequenceKeypoint.new(1, 1),
	})
end

-- Drawn studs (ArenaScale) that cover POP.Size pixels at the hull's distance, so the effect reads the same at every
-- zoom; the authored emitter is scaled straight to them.
local function studsForPopSize(hull: BasePart): number
	local camera = workspace.CurrentCamera
	local distance = (camera.CFrame.Position - hull.Position).Magnitude
	local visibleStuds = 2 * distance * math.tan(math.rad(camera.FieldOfView) / 2)
	return POP.Size * ScreenFit.Scale() / camera.ViewportSize.Y * visibleStuds
end

local function playEffect(userId: number, id: string, hull: BasePart, scale: number): boolean
	local name = effects[id]
	local assets = ReplicatedStorage:FindFirstChild(VFX_ASSETS)
	local folder = assets and assets:FindFirstChild(VFX_FOLDER)
	local template = if name and folder then folder:FindFirstChild(name) else nil
	local attachment = template and template:FindFirstChildOfClass("Attachment")
	if not attachment then
		return false
	end
	local effect = attachment:Clone()
	local emojiStuds = studsForPopSize(hull) * scale
	local factor = emojiStuds / VFX_EMOJI_STUDS
	local lifetime = 0
	local streams: { ParticleEmitter } = {}
	effect.Position = ArenaScale.Vector(Vector3.new(0, POP.StudsOffsetY * scale, 0))
	effect.Parent = hull
	pops:Add(effect, "Destroy", userId)
	for _, emitter in effect:GetDescendants() do
		if not emitter:IsA("ParticleEmitter") then
			continue
		end
		if emitter.Name == VFX_EMOJI_EMITTER then
			-- The emoji itself streams short-lived copies that flicker and can leave gaps with no emoji on
			-- screen, so it becomes one particle that pops in, rises and fades over the whole show.
			emitter.Enabled = false
			emitter.Lifetime = NumberRange.new(StickerConfig.ShowSeconds)
			emitter.Size = popSize(emitter.Size.Keypoints[1].Value * factor)
			emitter.Transparency = popFade(lowest(emitter.Transparency))
			emitter.Speed = NumberRange.new(emojiStuds * POP.FloatSizes / StickerConfig.ShowSeconds)
			emitter:Emit(1)
		else
			-- Sizes come out drawn from the factor; the authored speeds are full-size studs.
			emitter.Size = scaleSequence(emitter.Size, factor)
			emitter.Speed = NumberRange.new(ArenaScale.Studs(emitter.Speed.Min), ArenaScale.Studs(emitter.Speed.Max))
			emitter.Acceleration = ArenaScale.Vector(emitter.Acceleration)
			emitter.Enabled = true
			lifetime = math.max(lifetime, emitter.Lifetime.Max)
			table.insert(streams, emitter)
		end
	end
	task.delay(StickerConfig.ShowSeconds - POP.FadeSeconds, function()
		for _, emitter in streams do
			emitter.Enabled = false
		end
	end)
	task.delay(StickerConfig.ShowSeconds + lifetime, function()
		if pops:Get(userId) == effect then
			pops:Remove(userId)
		end
	end)
	return true
end

-- Pops sticker `id` over `hull` at `scale` of its match size; `key` names the pop, so a new one on the same tank
-- replaces the old.
local function popOn(key: number, id: string, hull: BasePart, size: number)
	local image = images[id]
	if not image or not hull.Parent then
		return
	end
	Sfx.Play(sounds[id] or POP.Sound, emojiVolume())
	if playEffect(key, id, hull, size) then
		return
	end

	local fit = ScreenFit.Scale()
	local gui = UiTheme.New("BillboardGui", {
		Name = "StickerPop",
		Size = UDim2.fromOffset(POP.Size * fit * size, POP.Size * fit * size),
		StudsOffset = ArenaScale.Vector(Vector3.new(0, POP.StudsOffsetY * size, 0)),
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
	}, gui) :: ImageLabel
	IconArt.Apply(label, image)
	local scale = UiTheme.New("UIScale", { Scale = 0 }, label) :: UIScale
	gui.Parent = hull
	pops:Add(gui, "Destroy", key)

	UiTheme.Tween(scale, POP.PopSeconds, { Scale = 1 }, Enum.EasingStyle.Back)
	UiTheme.Tween(gui, StickerConfig.ShowSeconds, {
		StudsOffset = ArenaScale.Vector(Vector3.new(0, (POP.StudsOffsetY + POP.FloatStuds) * size, 0)),
	}, Enum.EasingStyle.Sine)
	task.delay(math.max(0, StickerConfig.ShowSeconds - POP.FadeSeconds), function()
		if gui.Parent then
			UiTheme.Tween(label, POP.FadeSeconds, { ImageTransparency = 1 })
		end
	end)
	task.delay(StickerConfig.ShowSeconds, function()
		if pops:Get(key) == gui then
			pops:Remove(key)
		end
	end)
end

local function showSticker(data: any)
	if type(data) ~= "table" or type(data.userId) ~= "number" or type(data.id) ~= "string" then
		return
	end
	if not ClientSettings.Get("Stickers") then
		return
	end
	local tank = ArenaContext.tanks[data.userId]
	local model = if tank then tank.model else nil
	local hull = if model then model.hull else nil
	if hull then
		popOn(data.userId, data.id, hull, 1)
	end
end

-- Plays a sticker over any tank at `scale` of its match size, as the lobby range's emote preview does.
function StickerController:Preview(id: string, hull: BasePart, key: number, scale: number)
	popOn(key, id, hull, scale)
end

-- A particle emitted before its texture has loaded shows nothing, and panel icons first appear blurry,
-- so the emoji textures and sticker images load up front.
local function preloadStickers()
	-- Through image instances, never bare ids: PreloadAsync does not reliably fetch an id string (RewardArtController),
	-- so the stickers kept showing blurry on first sight. The stickers share sheets, so each sheet is fetched once.
	local content: { any } = {}
	local sheets: { [string]: boolean } = {}
	for _, sticker in StickerConfig.List do
		local image = IconArt.Image(sticker.image)
		if not sheets[image] then
			sheets[image] = true
			local holder = Instance.new("ImageLabel")
			holder.Image = image
			table.insert(content, holder)
		end
	end
	local assets = ReplicatedStorage:WaitForChild(VFX_ASSETS, WAIT_SECONDS)
	local folder = assets and assets:WaitForChild(VFX_FOLDER, WAIT_SECONDS)
	if folder then
		table.insert(content, folder)
	else
		log:WarnOnce(
			VFX_FOLDER,
			"ReplicatedStorage.%s.%s is missing; emotes show without their emoji particles",
			VFX_ASSETS,
			VFX_FOLDER
		)
	end
	local ok, err = pcall(ContentProvider.PreloadAsync, ContentProvider, content)
	if not ok then
		log:Info("emote art preload failed: %s; emotes may show blank until their art loads", tostring(err))
	end
end

function StickerController:Init()
	for _, sticker in StickerConfig.List do
		images[sticker.id] = sticker.image
		sounds[sticker.id] = sticker.sound
		effects[sticker.id] = sticker.vfx
	end
end

function StickerController:Start()
	janitor:Add(pops, "Destroy")
	janitor:Add(gridJanitor, "Destroy")
	janitor:Add(StickerShown.OnClientEvent:Connect(showSticker), "Disconnect")
	janitor:Add(CosmeticsSnapshot.OnClientEvent:Connect(onCosmetics), "Disconnect")
	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		local status = RoundView.StatusOf(data, Players.LocalPlayer.UserId)
		local active = data.phase == "Countdown" or data.phase == "Active"
		inMatch = active and status ~= nil and status ~= "Left"
		if not inMatch then
			self:Close()
			stopNudge()
			nudgedThisMatch = false
		end
		if not active then
			pops:Cleanup()
		end
	end), "Disconnect")

	task.spawn(bindHudButton)
	task.spawn(bindSpectateButton)
	janitor:Add(TurnState.OnClientEvent:Connect(function()
		-- After the arena has applied the new turn, so CanAim reads it.
		task.defer(maybeNudge)
	end), "Disconnect")
	task.spawn(preloadStickers)
	bind()
	RequestCosmetics:Fire({})
end

return StickerController
