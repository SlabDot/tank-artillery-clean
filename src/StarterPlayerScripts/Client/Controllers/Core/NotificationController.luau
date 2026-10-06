--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local UiMotion = require(script.Parent:WaitForChild("UiMotion"))

local Notify = Packet("Notify")

local Colors = UiTheme.Colors

local DISPLAY_ORDER = 100
local HOLD_SECONDS = 2.2
local FADE_SECONDS = 0.35
local MAX_VISIBLE = 3
local ENTER_FROM = 0.7
local BOTTOM_DEBOUNCE_SECONDS = 1.5
local KIND_COLORS: { [string]: Color3 } = {
	error = Colors.Bad,
	success = Colors.Good,
	purchase = Colors.Good,
	warn = Colors.Accent,
}
local KIND_SOUNDS: { [string]: string } = {
	error = "ErrorSound",
	success = "Success",
	purchase = "Success",
}

local NotificationController = {}

local janitor = Janitor.new()
local containers: { top: Frame?, bottom: Frame? } = { top = nil, bottom = nil }
local live: { top: { Frame }, bottom: { Frame } } = { top = {}, bottom = {} }
local lastBottomText = ""
local lastBottomAt = 0

local function ensureContainers()
	if containers.top then
		return
	end
	local gui = janitor:Add(UiTheme.Screen("Notifications", DISPLAY_ORDER, false), "Destroy") :: ScreenGui

	local top = UiTheme.Frame(gui, UDim2.fromOffset(460, 200), UDim2.new(0.5, 0, 0, 76), nil, "Top")
	top.AnchorPoint = Vector2.new(0.5, 0)
	top.BackgroundTransparency = 1
	UiTheme.BindScale(top)
	UiTheme.New("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 6),
	}, top)

	local bottom = UiTheme.Frame(gui, UDim2.fromOffset(460, 200), UDim2.new(0.5, 0, 1, -210), nil, "Bottom")
	bottom.AnchorPoint = Vector2.new(0.5, 1)
	bottom.BackgroundTransparency = 1
	UiTheme.BindScale(bottom)
	UiTheme.New("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		Padding = UDim.new(0, 6),
	}, bottom)

	containers.top, containers.bottom = top, bottom
end

local function fadeOut(toast: Frame)
	if not toast.Parent then
		return
	end
	local info = TweenInfo.new(FADE_SECONDS)
	TweenService:Create(toast, info, { BackgroundTransparency = 1 }):Play()
	for _, descendant in toast:GetDescendants() do
		if descendant:IsA("TextLabel") then
			TweenService:Create(descendant, info, { TextTransparency = 1 }):Play()
		elseif descendant:IsA("UIStroke") then
			TweenService:Create(descendant, info, { Transparency = 1 }):Play()
		elseif descendant:IsA("Frame") then
			TweenService:Create(descendant, info, { BackgroundTransparency = 1 }):Play()
		end
	end
	task.delay(FADE_SECONDS + 0.05, function()
		toast:Destroy()
	end)
end

local function makeToast(parent: Frame, text: string, kind: string?): Frame
	local toast = UiTheme.Frame(parent, UDim2.fromOffset(0, 40), nil, Colors.Ink, "Toast")
	toast.AutomaticSize = Enum.AutomaticSize.X
	toast.BackgroundTransparency = 0.12
	UiTheme.Corner(toast)
	UiTheme.Stroke(toast, Colors.Stroke, 1.5, 0.3)
	UiTheme.New("UIPadding", { PaddingLeft = UDim.new(0, 20), PaddingRight = UDim.new(0, 16) }, toast)

	local stripe = UiTheme.Frame(toast, UDim2.new(0, 5, 1, -12), UDim2.fromOffset(-14, 6), KIND_COLORS[kind or ""] or Colors.Blue)
	UiTheme.Corner(stripe, UDim.new(0.5, 0))

	local label = UiTheme.Label(toast, {
		text = text,
		size = UDim2.new(0, 0, 1, 0),
		textSize = 16,
	})
	label.AutomaticSize = Enum.AutomaticSize.X
	label.TextTruncate = Enum.TextTruncate.None
	return toast
end

function NotificationController:Show(text: string, kind: string?, bottom: boolean?)
	ensureContainers()
	local container = if bottom then containers.bottom else containers.top
	if not container then
		return
	end
	Sfx.Play(KIND_SOUNDS[kind or ""] or "Notification")

	local toasts = if bottom then live.bottom else live.top
	local toast = makeToast(container, tostring(text), kind)
	UiMotion.Pop(toast, ENTER_FROM)
	if kind == "error" then
		UiMotion.Shake(toast)
	end
	table.insert(toasts, toast)
	while #toasts > MAX_VISIBLE do
		fadeOut(table.remove(toasts, 1) :: Frame)
	end
	task.delay(HOLD_SECONDS, function()
		local index = table.find(toasts, toast)
		if index then
			table.remove(toasts, index)
		end
		fadeOut(toast)
	end)
end

function NotificationController:ShowBottom(text: string, kind: string?)
	local now = os.clock()
	if text == lastBottomText and now - lastBottomAt < BOTTOM_DEBOUNCE_SECONDS then
		return
	end
	lastBottomText = text
	lastBottomAt = now
	self:Show(text, kind, true)
end

function NotificationController:Init() end

function NotificationController:Start()
	ensureContainers()
	janitor:Add(Notify.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and type(data.text) == "string" then
			self:Show(data.text, if type(data.kind) == "string" then data.kind else nil)
		end
	end), "Disconnect")
end

return NotificationController
