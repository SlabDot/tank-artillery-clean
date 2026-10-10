--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local UiMotion = require(script.Parent:WaitForChild("UiMotion"))
local UiFocus = require(script.Parent:WaitForChild("UiFocus"))

local Notify = Packet("Notify")

local GUI_NAME = "Notifications"
local ROOT_NAME = "Toasts"
local TEMPLATE_NAME = "toast"
local TEXT_NAME = "text"
local HOLD_SECONDS = 2.2
local EXIT_SECONDS = 0.2
local MAX_VISIBLE = 3
local ENTER_FROM = 0.7
local BOTTOM_DEBOUNCE_SECONDS = 1.5
-- While a menu has focus the top stack rises to the screen's edge, clear of the panel's header.
local MENU_LIFT = UDim2.fromScale(0, -0.17)
local KIND_SOUNDS: { [string]: string } = {
	error = "ErrorSound",
	success = "Success",
	purchase = "Success",
}

local NotificationController = {}

local janitor = Janitor.new()
local ui: { top: GuiObject?, bottom: GuiObject?, templates: { [string]: GuiObject } } = {
	top = nil,
	bottom = nil,
	templates = {},
}
local live: { top: { GuiObject }, bottom: { GuiObject } } = { top = {}, bottom = {} }
local order = 0
local lastBottomText = ""
local lastBottomAt = 0

local function dismiss(toast: GuiObject)
	if not toast.Parent then
		return
	end
	local info = TweenInfo.new(EXIT_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	local scale = toast:FindFirstChildOfClass("UIScale")
	if scale then
		TweenService:Create(scale, info, { Scale = 0 }):Play()
	end
	if toast:IsA("CanvasGroup") then
		TweenService:Create(toast, info, { GroupTransparency = 1 }):Play()
	end
	task.delay(EXIT_SECONDS + 0.05, function()
		toast:Destroy()
	end)
end

local function templateFor(kind: string?): GuiObject?
	return ui.templates[`{TEMPLATE_NAME}_{kind or ""}`] or ui.templates[TEMPLATE_NAME]
end

local function bindScreen(gui: Instance)
	local root = gui:FindFirstChild(ROOT_NAME)
	if not root then
		warn(`[NotificationController] {GUI_NAME}/{ROOT_NAME} is missing`)
		return
	end
	-- A Studio preview that hides the stack and gets saved would silence every toast while their sounds still play.
	if root:IsA("GuiObject") then
		root.Visible = true
	end
	local top, bottom = root:FindFirstChild("top"), root:FindFirstChild("bottom")
	ui.top = if top and top:IsA("GuiObject") then top else nil
	ui.bottom = if bottom and bottom:IsA("GuiObject") then bottom else ui.top
	-- Toasts are authored in pixels so the plate can 9-slice and grow with its text; the stacks scale with the screen.
	for _, stack in { ui.top, ui.bottom } do
		if stack and not stack:FindFirstChild("ViewScale") then
			UiTheme.BindScale(stack)
		end
	end
	if ui.top then
		UiFocus.RegisterHud(ui.top, MENU_LIFT)
	end
	for _, child in root:GetChildren() do
		if child:IsA("GuiObject") and string.sub(child.Name, 1, #TEMPLATE_NAME) == TEMPLATE_NAME then
			child.Visible = false
			ui.templates[child.Name] = child
		end
	end
	if not ui.top or not ui.templates[TEMPLATE_NAME] then
		warn(`[NotificationController] {GUI_NAME}/{ROOT_NAME} needs a 'top' frame and a '{TEMPLATE_NAME}' template`)
	end
end

function NotificationController:Show(text: string, kind: string?, bottom: boolean?)
	local container = if bottom then ui.bottom else ui.top
	local template = templateFor(kind)
	if not container or not template then
		return
	end
	Sfx.Play(KIND_SOUNDS[kind or ""] or "Notification")

	local toast = template:Clone()
	local label = toast:FindFirstChild(TEXT_NAME, true)
	if label and (label:IsA("TextLabel") or label:IsA("TextButton")) then
		label.Text = tostring(text)
	end
	order += 1
	toast.LayoutOrder = order
	toast.Name = TEMPLATE_NAME
	toast.Visible = true
	toast.Parent = container
	UiMotion.Pop(toast, ENTER_FROM)
	if kind == "error" then
		UiMotion.Shake(toast)
	end

	local toasts = if bottom then live.bottom else live.top
	table.insert(toasts, toast)
	while #toasts > MAX_VISIBLE do
		dismiss(table.remove(toasts, 1) :: GuiObject)
	end
	task.delay(HOLD_SECONDS, function()
		local index = table.find(toasts, toast)
		if index then
			table.remove(toasts, index)
		end
		dismiss(toast)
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
	janitor:Add(Notify.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and type(data.text) == "string" then
			self:Show(data.text, if type(data.kind) == "string" then data.kind else nil)
		end
	end), "Disconnect")
	if not StarterGui:FindFirstChild(GUI_NAME) then
		warn(`[NotificationController] StarterGui.{GUI_NAME} is not authored; notifications are hidden`)
		return
	end
	bindScreen(ClientReady.WaitForGui(GUI_NAME))
end

return NotificationController
