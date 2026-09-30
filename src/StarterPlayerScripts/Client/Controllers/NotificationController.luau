--!strict
-- Toasts are clones of the authored HUD.Toast template (HUD.OfflineText as a fallback), so restyling the
-- template in Studio restyles every notification. Toast must not get a UIAspectRatioConstraint: it would
-- drive height from width and make short and long messages stack at different heights.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local UIKit = require(ReplicatedStorage.Shared.Util.UIKit)
local WorldLabel = require(ReplicatedStorage.Shared.Util.WorldLabel)

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)

local player = Players.LocalPlayer

-- `kind` only picks the sound. Tinting the text clashed with the authored plate, so the colour is used
-- by the code fallback alone.
local FALLBACK_TEXT_COLOR = Color3.fromRGB(255, 255, 255)

local LAYER_NAME = "Notifications"
local DISPLAY_ORDER = 5000

-- The stack is a queue: a toast past MAX_VISIBLE retires the oldest unpinned one through its normal fade.
local HOLD_SECONDS = 1.8
local MAX_VISIBLE = 3

local NotificationController = {}

function NotificationController:_ensureContainer(bottom: boolean?): Frame?
	self._containers = self._containers or {}
	local key = bottom and "bottom" or "top"
	local cached = self._containers[key]
	if cached and cached.Parent then
		return cached
	end

	local playerGui = player:WaitForChild("PlayerGui", 30) :: Instance?
	if not playerGui then return nil end

	-- Toasts get their own ScreenGui far above everything: ZIndex cannot lift them over a panel that is its
	-- own ScreenGui with a higher DisplayOrder, and toasts fire exactly while shops are open.
	local layer = playerGui:FindFirstChild(LAYER_NAME)
	if not (layer and layer:IsA("ScreenGui")) then
		local gui = Instance.new("ScreenGui")
		gui.Name = LAYER_NAME
		gui.DisplayOrder = DISPLAY_ORDER
		gui.IgnoreGuiInset = true
		gui.ResetOnSpawn = false
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		gui.Enabled = true
		layer = gui
		gui.Parent = playerGui
	end
	local parent: Instance = layer

	local name = bottom and "ToastContainerBottom" or "ToastContainer"
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Frame") then
		self._containers[key] = existing
		return existing
	end

	local container = Instance.new("Frame")
	container.Name = name
	container.BackgroundTransparency = 1
	container.Size = UDim2.fromScale(0.5, 0.35)
	container.ZIndex = 50
	-- Not Active: an input-swallowing frame over an open shop would make the shop unusable.
	container.Active = false
	if bottom then
		container.AnchorPoint = Vector2.new(0.5, 1)
		container.Position = UDim2.fromScale(0.5, 0.86)
	else
		-- Low enough to clear the top HUD bar.
		container.AnchorPoint = Vector2.new(0.5, 0)
		container.Position = UDim2.fromScale(0.5, 0.2)
	end
	container.Parent = parent

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = bottom and Enum.VerticalAlignment.Bottom or Enum.VerticalAlignment.Top
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 4)
	layout.Parent = container

	self._containers[key] = container
	return container
end

function NotificationController:Show(text: string, kind: string?, bottom: boolean?)
	local container = self:_ensureContainer(bottom)
	if not container then return end

	local SFXController = Loader.SFXController
	if SFXController and typeof(SFXController.Play) == "function" then
		local soundKey
		if kind == "error" then
			soundKey = "ErrorSound"
		elseif kind == "success" or kind == "purchase" then
			soundKey = "Success"
		else
			soundKey = "Notification"
		end
		pcall(function() SFXController:Play(soundKey) end)
	end

	local toast = self:_makeToast(container, text, kind)

	task.delay(HOLD_SECONDS, function()
		self:_fadeOutToast(toast)
	end)
end

local TEMPLATE_NAMES = { "Toast", "OfflineText" }
local pristine: GuiObject? = nil
local warnedMissing = false

-- A pristine copy is cached on first hit because other systems move and hide the live banner. A miss is
-- not cached: early toasts can beat the HUD into the tree.
local function template(): GuiObject?
	if pristine then return pristine end

	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	local hud = playerGui and playerGui:FindFirstChild("HUD")
	if hud then
		for _, name in ipairs(TEMPLATE_NAMES) do
			local live = hud:FindFirstChild(name)
			if live and live:IsA("GuiObject") then
				local copy = (live :: GuiObject):Clone()
				copy.Name = "ToastTemplate"
				copy.Visible = true
				pristine = copy
				return pristine
			end
		end
	end

	if not warnedMissing then
		warnedMissing = true
		warn(("[Notification] no HUD toast template (%s) yet - using the code style until there is")
			:format(table.concat(TEMPLATE_NAMES, " / ")))
	end
	return nil
end

-- Fades return to each layer's authored transparency, not 0, so the banner's design survives a fade.
type Fade = { inst: Instance, prop: string, value: number }

local function collectFades(root: Instance): { Fade }
	local out: { Fade } = {}
	local function visit(inst: Instance)
		if inst:IsA("GuiObject") then
			out[#out + 1] = { inst = inst, prop = "BackgroundTransparency", value = inst.BackgroundTransparency }
		end
		if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
			out[#out + 1] = { inst = inst, prop = "TextTransparency", value = (inst :: any).TextTransparency }
			out[#out + 1] = { inst = inst, prop = "TextStrokeTransparency", value = (inst :: any).TextStrokeTransparency }
		end
		if inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
			out[#out + 1] = { inst = inst, prop = "ImageTransparency", value = (inst :: any).ImageTransparency }
		end
		if inst:IsA("UIStroke") then
			out[#out + 1] = { inst = inst, prop = "Transparency", value = inst.Transparency }
		end
		for _, child in ipairs(inst:GetChildren()) do
			visit(child)
		end
	end
	visit(root)
	return out
end

-- `alpha` 0 = fully authored, 1 = fully invisible.
local function applyFade(fades: { Fade }, alpha: number, seconds: number?)
	local info = TweenInfo.new(seconds or 0.25)
	for _, f in ipairs(fades) do
		local target = f.value + (1 - f.value) * alpha
		if seconds then
			TweenService:Create(f.inst, info, { [f.prop] = target }):Play()
		else
			(f.inst :: any)[f.prop] = target
		end
	end
end

-- The OUTER label of the kit's shadow + face pair; UIKit.SetText writes both.
local function bannerLabel(root: GuiObject): TextLabel?
	if root:IsA("TextLabel") then return root end
	return root:FindFirstChildWhichIsA("TextLabel", true)
end

-- Marked-up text goes to the face; the shadow gets the same sentence stripped of tags, or it would be
-- painted in the markup colour. Plain text keeps RichText off so a stray "<" is never read as markup.
local function setToastText(label: TextLabel?, text: string)
	if not label then return end
	text = tostring(text)
	if not text:find("<", 1, true) then
		label.RichText = false
		for _, child in ipairs(label:GetDescendants()) do
			if child:IsA("TextLabel") then child.RichText = false end
		end
		UIKit.SetText(label, text)
		return
	end

	local plain = (text:gsub("<[^<>]->", ""))
	label.RichText = true
	label.Text = plain
	for _, child in ipairs(label:GetDescendants()) do
		if child:IsA("TextLabel") then
			child.RichText = true
			child.Text = text
		end
	end
	-- The code fallback has no face layer, so its lone label carries the markup itself.
	if not label:FindFirstChildWhichIsA("TextLabel", true) then
		label.Text = text
	end
end

-- Back/Out pop in; Quad/In shrink out, timed to finish with the 0.4s fade.
local TOAST_IN_SCALE = 0.82
local TOAST_OUT_SCALE = 0.92
local TOAST_IN_EASE = TweenInfo.new(0.30, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local TOAST_OUT_EASE = TweenInfo.new(0.40, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

export type Toast = {
	root: GuiObject,
	label: TextLabel?,
	scale: UIScale?,
	fades: { Fade },
	pinned: boolean?,
	done: boolean?,
}

-- Pinned toasts are never retired early but still take a slot, so the stack never grows past the cap.
function NotificationController:_track(key: string, toast: Toast)
	self._live = self._live or {}
	local list = self._live[key]
	if not list then
		list = {}
		self._live[key] = list
	end

	for i = #list, 1, -1 do
		if not list[i].root.Parent then
			table.remove(list, i)
		end
	end

	list[#list + 1] = toast

	local overflow = #list - MAX_VISIBLE
	local i = 1
	while overflow > 0 and i <= #list do
		local old = list[i]
		if old ~= toast and not old.pinned then
			table.remove(list, i)
			self:_fadeOutToast(old)
			overflow -= 1
		else
			i += 1
		end
	end
end

function NotificationController:_makeToast(container: Frame, text: string, kind: string?, pinned: boolean?): Toast
	local root: GuiObject
	local label: TextLabel?

	local proto = template()
	if proto then
		root = proto:Clone()
		root.Name = "Toast"
		root.Visible = true
		-- ZIndex stays as authored. The template is sized in scale against the whole HUD, so divide by the
		-- container's scale to keep its real on-screen size.
		local cs = container.Size
		local sx = (cs.X.Scale > 0) and (root.Size.X.Scale / cs.X.Scale) or root.Size.X.Scale
		local sy = (cs.Y.Scale > 0) and (root.Size.Y.Scale / cs.Y.Scale) or root.Size.Y.Scale
		root.Size = UDim2.new(sx, root.Size.X.Offset, sy, root.Size.Y.Offset)
		root.AnchorPoint = Vector2.new(0.5, 0)
		root.Position = UDim2.fromScale(0.5, 0)

		label = bannerLabel(root)
		if label then
			-- Arbitrary text has to scale to the plate, on BOTH layers, or the face overflows its shadow.
			label.TextScaled = true
			for _, child in ipairs(label:GetDescendants()) do
				if child:IsA("TextLabel") then child.TextScaled = true end
			end
			setToastText(label, tostring(text))
		end
	else
		-- No authored banner yet: a plain plate built from the game's WorldLabel text tokens.
		local plate = Instance.new("Frame")
		plate.Name = "Toast"
		plate.AutomaticSize = Enum.AutomaticSize.X
		plate.Size = UDim2.new(0, 0, 0, 34)
		plate.BackgroundColor3 = WorldLabel.Ink
		plate.BackgroundTransparency = 0.15
		plate.BorderSizePixel = 0
		plate.ZIndex = 51

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 10)
		corner.Parent = plate

		local edge = Instance.new("UIStroke")
		edge.Color = Color3.new(0, 0, 0)
		edge.Thickness = 2
		edge.Transparency = 0.3
		edge.Parent = plate

		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 14)
		pad.PaddingRight = UDim.new(0, 14)
		pad.Parent = plate

		local txt = Instance.new("TextLabel")
		txt.Name = "Label"
		txt.AutomaticSize = Enum.AutomaticSize.X
		txt.Size = UDim2.new(0, 0, 1, 0)
		txt.BackgroundTransparency = 1
		txt.Font = WorldLabel.Font
		txt.TextSize = 18
		txt.TextColor3 = FALLBACK_TEXT_COLOR
		txt.TextStrokeTransparency = 1
		txt.Text = ""
		txt.ZIndex = 52
		local ts = Instance.new("UIStroke")
		ts.Color = WorldLabel.Ink
		ts.Thickness = 2
		ts.Parent = txt
		txt.Parent = plate

		root = plate
		label = txt
		setToastText(txt, tostring(text))
	end

	root.Parent = container

	local fades = collectFades(root)
	applyFade(fades, 1)
	applyFade(fades, 0, 0.25)

	-- UIScale, not Position: the UIListLayout rewrites Position every frame.
	local scale = Instance.new("UIScale")
	scale.Name = "ToastScale"
	scale.Scale = TOAST_IN_SCALE
	scale.Parent = root
	TweenService:Create(scale, TOAST_IN_EASE, { Scale = 1 }):Play()

	local toast: Toast = { root = root, label = label, fades = fades, scale = scale, pinned = pinned }
	self:_track(container.Name, toast)
	return toast
end

function NotificationController:_fadeOutToast(toast: Toast)
	-- An early-retired toast still has its HOLD_SECONDS timer in flight.
	if toast.done or not toast.root.Parent then return end
	toast.done = true
	applyFade(toast.fades, 1, 0.4)
	if toast.scale then
		TweenService:Create(toast.scale, TOAST_OUT_EASE, { Scale = TOAST_OUT_SCALE }):Play()
	end
	task.delay(0.45, function()
		if toast.root.Parent then toast.root:Destroy() end
	end)
end

-- `format` gets whole seconds left. No sound: the caller owns its own fanfare.
function NotificationController:ShowCountdown(format: (number) -> string, kind: string?, duration: number)
	local container = self:_ensureContainer(false)
	if not container then return end

	local toast = self:_makeToast(container, format(math.ceil(duration)), kind, true)
	task.spawn(function()
		local endsAt = os.clock() + duration
		while toast.root.Parent do
			local remain = math.ceil(endsAt - os.clock())
			if remain <= 0 then break end
			setToastText(toast.label, format(remain))
			task.wait(0.25)
		end
		self:_fadeOutToast(toast)
	end)
end

-- Debounced so repeated clicks on the same blocked target don't stack duplicates.
function NotificationController:ShowBottom(text: string, kind: string?)
	local now = os.clock()
	if self._lastBottom == text and now - (self._lastBottomAt or 0) < 1.5 then
		return
	end
	self._lastBottom = text
	self._lastBottomAt = now
	self:Show(text, kind, true)
end

-- Stays up until HidePersistent. Pinned, and silent because callers rewrite it often. Returns nil if the
-- PlayerGui never arrived.
function NotificationController:ShowPersistent(text: string, kind: string?, bottom: boolean?): Toast?
	local container = self:_ensureContainer(bottom)
	if not container then return nil end
	return self:_makeToast(container, text, kind, true)
end

-- A no-op once hidden, so callers don't have to track its lifetime.
function NotificationController:UpdatePersistent(toast: Toast?, text: string)
	if not (toast and toast.root.Parent) then return end
	setToastText(toast.label, text)
end

function NotificationController:HidePersistent(toast: Toast?)
	if not toast then return end
	self:_fadeOutToast(toast)
end

function NotificationController:Init() end

function NotificationController:Start()
	local NotifyPacket = Packet("Notify")
	NotifyPacket.OnClientEvent:Connect(function(data)
		if type(data) == "table" and data.text then
			self:Show(data.text, data.kind)
		end
	end)
end

return NotificationController
