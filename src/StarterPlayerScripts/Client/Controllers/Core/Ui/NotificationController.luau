--!strict
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local UiMotion = require("./UiMotion")
local UiFocus = require("./UiFocus")

local Notify = Packet("Notify")
local PartyLeave = Packet("PartyLeave")
local RoundState = Packet("RoundState")

local GUI_NAME = "Notifications"
local ROOT_NAME = "Toasts"
local TEMPLATE_NAME = "toast"
local TEXT_NAME = "text"
local HOLD_SECONDS = 2.2
local EXIT_SECONDS = 0.2
local MAX_VISIBLE = 2
-- Everything but errors and warnings waits its turn: one toast at a time, this far apart, and only the newest few
-- wait (older ones are dropped), so a burst (a round's rewards, joining) never floods the screen.
local MIN_GAP_SECONDS = 0.8
local MAX_QUEUED = 3
-- Errors and warnings answer something the player just did, so they show at once, even mid-match.
local URGENT_KINDS: { [string]: boolean } = { error = true, warn = true }
-- A reward reveal (RewardRevealController's focus key) or a lobby guide hint has the player's attention; other
-- toasts wait for it rather than piling on top.
local REVEAL_FOCUS = "RewardReveal"
local BUSY_POLL_SECONDS = 0.25
local ENTER_FROM = 0.7
local ENTER_FADE_SECONDS = 0.15
local BOTTOM_DEBOUNCE_SECONDS = 1.5
-- While a menu has focus the top stack rises to the screen's edge, clear of the panel's header.
local MENU_LIFT = UDim2.fromScale(0, -0.17)
-- A toast can carry one action button (`toast_action/action_button`): the server names the action, the client
-- knows what it does. It stays up longer so there is time to press it.
local ACTION_TEMPLATE = "toast_action"
local ACTION_HOLD_SECONDS = 5
local ACTIONS: { [string]: { label: string, run: () -> () } } = {
	LeaveParty = {
		label = "LEAVE PARTY",
		run = function()
			PartyLeave:Fire({})
		end,
	},
}
local KIND_SOUNDS: { [string]: string } = {
	error = "ErrorSound",
	success = "Success",
	purchase = "Success",
}

type Action = { label: string, run: () -> () }
type Queued = { text: string, kind: string?, bottom: boolean?, action: string?, custom: Action? }

local NotificationController = {}

local log = Log.new("NotificationController")
local janitor = Janitor.new()
local ui: { top: GuiObject?, bottom: GuiObject?, match: GuiObject?, templates: { [string]: GuiObject } } = {
	top = nil,
	bottom = nil,
	match = nil,
	templates = {},
}
local live: { top: { GuiObject }, bottom: { GuiObject }, match: { GuiObject } } = { top = {}, bottom = {}, match = {} }
local order = 0
-- A repeated message re-pops the toast already showing it instead of stacking a copy.
local shown: { [GuiObject]: { text: string, token: number } } = {}
local lastBottomText = ""
local lastBottomAt = 0
local queue: { Queued } = {}
-- Toasts with a button, held from the moment the player is in a match (results screen included) until they are back
-- in the lobby: a button over the result screen is covered or lost to the trip home.
local forLobby: { Queued } = {}
local lastShownAt = 0
local pumping = false
-- While the player's own round is being played, everything else waits for it to end.
local holding = false
-- In a match toasts sit in their own stack just under the match header; in the tutorial match its hints have the top,
-- so they use the bottom.
local inMatch = false
local tutorial = false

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
		shown[toast] = nil
		toast:Destroy()
	end)
end

local function templateFor(kind: string?): GuiObject?
	return ui.templates[`{TEMPLATE_NAME}_{kind or ""}`] or ui.templates[TEMPLATE_NAME]
end

local function bindScreen(gui: Instance)
	local root = gui:FindFirstChild(ROOT_NAME)
	if not root then
		log:WarnOnce(ROOT_NAME, "%s/%s is missing; toasts are not shown", GUI_NAME, ROOT_NAME)
		return
	end
	-- A Studio preview that hides the stack and gets saved would silence every toast while their sounds still play.
	if root:IsA("GuiObject") then
		root.Visible = true
	end
	local top, bottom, match = root:FindFirstChild("top"), root:FindFirstChild("bottom"), root:FindFirstChild("match")
	ui.top = if top and top:IsA("GuiObject") then top else nil
	ui.bottom = if bottom and bottom:IsA("GuiObject") then bottom else ui.top
	ui.match = if match and match:IsA("GuiObject") then match else ui.bottom
	-- Toasts are authored in pixels so the plate can 9-slice and grow with its text; the stacks scale with the screen.
	for _, stack in { ui.top, ui.bottom, ui.match } do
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
		log:WarnOnce(
			"top_template",
			"%s/%s needs a 'top' frame and a '%s' template; top toasts can't be shown",
			GUI_NAME,
			ROOT_NAME,
			TEMPLATE_NAME
		)
	end
end

local function holdThenDismiss(toast: GuiObject, toasts: { GuiObject }, hold: number?)
	local entry = shown[toast]
	if not entry then
		return
	end
	entry.token += 1
	local token = entry.token
	task.delay(hold or HOLD_SECONDS, function()
		if shown[toast] ~= entry or entry.token ~= token then
			return
		end
		local index = table.find(toasts, toast)
		if index then
			table.remove(toasts, index)
		end
		dismiss(toast)
	end)
end

local function findShown(toasts: { GuiObject }, text: string): GuiObject?
	for _, toast in toasts do
		local entry = shown[toast]
		if entry and entry.text == text then
			return toast
		end
	end
	return nil
end

local function present(text: string, kind: string?, bottom: boolean?, action: string?, custom: Action?)
	local container, toasts = ui.top, live.top
	if bottom or (inMatch and tutorial) then
		container, toasts = ui.bottom, live.bottom
	elseif inMatch then
		container, toasts = ui.match, live.match
	end
	local spec: Action? = custom or (if action then ACTIONS[action] else nil)
	local template = if spec then ui.templates[ACTION_TEMPLATE] or templateFor(kind) else templateFor(kind)
	if not container or not template then
		return
	end
	Sfx.Play(KIND_SOUNDS[kind or ""] or "Notification")
	lastShownAt = os.clock()
	local repeated = findShown(toasts, text)
	if repeated then
		UiMotion.Pop(repeated, ENTER_FROM)
		holdThenDismiss(repeated, toasts)
		return
	end

	local toast = template:Clone()
	local label = toast:FindFirstChild(TEXT_NAME, true)
	if label and (label:IsA("TextLabel") or label:IsA("TextButton")) then
		label.Text = tostring(text)
	end
	order += 1
	toast.LayoutOrder = order
	toast.Name = TEMPLATE_NAME
	toast.Visible = true
	if toast:IsA("CanvasGroup") then
		toast.GroupTransparency = 1
		TweenService:Create(toast, TweenInfo.new(ENTER_FADE_SECONDS), { GroupTransparency = 0 }):Play()
	end
	toast.Parent = container
	UiMotion.Pop(toast, ENTER_FROM)
	if kind == "error" then
		UiMotion.Shake(toast)
	end

	shown[toast] = { text = text, token = 0 }
	table.insert(toasts, toast)
	while #toasts > MAX_VISIBLE do
		dismiss(table.remove(toasts, 1) :: GuiObject)
	end
	local button = toast:FindFirstChild("action_button", true)
	if button and button:IsA("GuiButton") then
		button.Visible = spec ~= nil
		if spec then
			local caption = button:FindFirstChild("button_text")
			if caption and caption:IsA("TextLabel") then
				caption.Text = spec.label
			end
			UiMotion.Button(button)
			button.Activated:Connect(function()
				spec.run()
				local index = table.find(toasts, toast)
				if index then
					table.remove(toasts, index)
				end
				dismiss(toast)
			end)
		end
	end
	holdThenDismiss(toast, toasts, if spec then ACTION_HOLD_SECONDS else nil)
end

local function hasButton(item: Queued): boolean
	return item.action ~= nil or item.custom ~= nil
end

local function holdForLobby(item: Queued)
	for _, waiting in forLobby do
		if waiting.text == item.text then
			return
		end
	end
	table.insert(forLobby, item)
	while #forLobby > MAX_QUEUED do
		table.remove(forLobby, 1)
	end
end

local function busy(): boolean
	local guide = Loader.LobbyGuideController
	return UiFocus.Holds(REVEAL_FOCUS) or (guide ~= nil and guide:IsShowing())
end

local function pump()
	if pumping then
		return
	end
	pumping = true
	task.spawn(function()
		while #queue > 0 and not holding do
			if busy() then
				task.wait(BUSY_POLL_SECONDS)
				continue
			end
			local wait = MIN_GAP_SECONDS - (os.clock() - lastShownAt)
			if wait > 0 then
				task.wait(wait)
				continue
			end
			local nextToast = table.remove(queue, 1) :: Queued
			if inMatch and hasButton(nextToast) then
				holdForLobby(nextToast)
				continue
			end
			present(nextToast.text, nextToast.kind, nextToast.bottom, nextToast.action, nextToast.custom)
		end
		pumping = false
	end)
end

-- `action` names an ACTIONS entry whose button the toast carries.
function NotificationController:Show(text: string, kind: string?, bottom: boolean?, action: string?)
	text = tostring(text)
	if URGENT_KINDS[kind or ""] then
		present(text, kind, bottom, action)
		return
	end
	for _, waiting in queue do
		if waiting.text == text then
			return
		end
	end
	table.insert(queue, { text = text, kind = kind, bottom = bottom, action = action })
	while #queue > MAX_QUEUED do
		table.remove(queue, 1)
	end
	pump()
end

-- A toast whose button runs `run`, for client-side nudges such as "★2 ready: CLAIM".
function NotificationController:ShowAction(text: string, kind: string?, label: string, run: () -> ())
	for _, waiting in queue do
		if waiting.text == text then
			return
		end
	end
	table.insert(queue, { text = text, kind = kind, custom = { label = label, run = run } })
	while #queue > MAX_QUEUED do
		table.remove(queue, 1)
	end
	pump()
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
			local action = if type(data.action) == "string" and ACTIONS[data.action] then data.action else nil
			self:Show(data.text, if type(data.kind) == "string" then data.kind else nil, nil, action)
		end
	end), "Disconnect")
	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		inMatch = data.phase ~= "Lobby" and RoundView.InMatch(data, Players.LocalPlayer.UserId)
		tutorial = inMatch and data.practice == "First"
		holding = data.phase == "Active" and inMatch
		if not inMatch and #forLobby > 0 then
			for _, item in forLobby do
				table.insert(queue, item)
			end
			table.clear(forLobby)
		end
		if not holding then
			pump()
		end
	end), "Disconnect")
	if not StarterGui:FindFirstChild(GUI_NAME) then
		log:WarnOnce(GUI_NAME, "StarterGui.%s is not authored; notifications are hidden", GUI_NAME)
		return
	end
	bindScreen(ClientReady.WaitForGui(GUI_NAME))
end

return NotificationController
