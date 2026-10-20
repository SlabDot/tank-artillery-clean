--!strict
local RunService = game:GetService("RunService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local LobbyPace = require("../LobbyPace")

local StreakSaveOffer = Packet("StreakSaveOffer")
local PromptProduct = Packet("PromptProduct")
local RestoreStreakWithMedals = Packet("RestoreStreakWithMedals")

local GUI_NAME = "StreakSave"
-- Shown after the results screen has had its moment, then only when the lobby's pace gives it a turn (LobbyPace).
local SHOW_DELAY = 3
local MOMENT = "StreakSave"
local TURN_POLL_SECONDS = 0.5
local POP_FROM = 0.6
local POP_SECONDS = 0.45
local DROP_FROM = UDim2.fromScale(0, -0.12)
local TILT_FROM = -8
local FLAME_DELAY = 0.25
local FLAME_FROM = 2.2
local FLAME_SECONDS = 0.35
local FLAME_PULSE = 0.05
local COUNT_SECONDS = 0.5
local RAYS_DEGREES_PER_SECOND = 25
local BUTTON_DELAY = 0.5
local BUTTON_BREATHE = 0.035
local HURRY_SECONDS = 60
local HURRY_COLOR = Color3.fromRGB(255, 70, 60)
local CLOSE_SECONDS = 0.18
local TITLE_STYLE = "Fire"

-- The authored StreakSave popup: the lost streak on a flame, a countdown, and a restore for Medals or Robux at the
-- player's price step for today (the server says which; each restore that day costs the next step).
local StreakSaveController = {}

local log = Log.new("StreakSaveController")

type Ui = {
	backdrop: GuiObject,
	window: GuiObject,
	home: UDim2,
	pop: UIScale?,
	flame: GuiObject?,
	rays: GuiObject?,
	buttons: { GuiObject },
	timerColor: Color3,
	streak: TextLabel?,
	message: TextLabel?,
	timer: TextLabel?,
	medals: TextLabel?,
	robux: TextLabel?,
	step: TextLabel?,
}

local janitor = Janitor.new()
local showJanitor = Janitor.new()
local ui: Ui? = nil
local offerToken = 0

local function text(root: Instance, name: string): TextLabel?
	local found = root:FindFirstChild(name, true)
	return if found and found:IsA("TextLabel") then found else nil
end

local function setText(label: TextLabel?, value: string)
	if label then
		label.Text = value
	end
end

local function scaleOf(object: GuiObject): UIScale
	local found = object:FindFirstChild("Motion")
	if found and found:IsA("UIScale") then
		return found
	end
	local created = Instance.new("UIScale")
	created.Name = "Motion"
	created.Parent = object
	return created
end

-- Pops the window shut, then hides it.
local function hide()
	offerToken += 1
	local token = offerToken
	showJanitor:Cleanup()
	LobbyPace.SetBusy(GUI_NAME, false)
	local view = ui
	if not view or not view.backdrop.Visible then
		return
	end
	if view.pop then
		UiTheme.Tween(view.pop, CLOSE_SECONDS, { Scale = 0.7 })
	end
	task.delay(CLOSE_SECONDS, function()
		if offerToken == token then
			view.backdrop.Visible = false
		end
	end)
end

-- The window drops in tilted and settles; the flame slams in and the lost streak counts up on it.
local function animateIn(view: Ui, streak: number)
	local window = view.window
	window.Position = view.home + DROP_FROM
	window.Rotation = TILT_FROM
	showJanitor:Add(UiTheme.Tween(window, POP_SECONDS, { Position = view.home, Rotation = 0 }, Enum.EasingStyle.Back), "Cancel")
	if view.pop then
		view.pop.Scale = POP_FROM
		showJanitor:Add(UiTheme.Tween(view.pop, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back), "Cancel")
	end
	local flame = view.flame
	if flame then
		local slam = scaleOf(flame)
		slam.Scale = 0
		task.delay(FLAME_DELAY, function()
			slam.Scale = FLAME_FROM
			UiTheme.Tween(slam, FLAME_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
			Sfx.Play("Transition_Slam", 0.4)
		end)
	end
	local label = view.streak
	if label then
		label.Text = "0"
		task.delay(FLAME_DELAY, function()
			local started = os.clock()
			while os.clock() - started < COUNT_SECONDS and label.Parent do
				local t = (os.clock() - started) / COUNT_SECONDS
				label.Text = tostring(math.floor(streak * (1 - (1 - t) ^ 3) + 0.5))
				task.wait()
			end
			label.Text = tostring(streak)
		end)
	end
	for index, button in view.buttons do
		local grow = scaleOf(button)
		grow.Scale = 0
		task.delay(BUTTON_DELAY + index * 0.08, function()
			UiTheme.Tween(grow, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
			Sfx.Play("UI_Pop", 0.4, 0.9 + index * 0.1)
		end)
	end
end

local function show(data: { [string]: any }, token: number)
	local view = ui
	if not view or token ~= offerToken then
		return
	end
	local streak = math.floor(tonumber(data.streak) or 0)
	setText(view.streak, tostring(streak))
	setText(view.message, `SAVE YOUR {streak} WIN STREAK!`)
	setText(view.medals, Format.Comma(tonumber(data.medals) or 0))
	setText(view.robux, Format.Comma(tonumber(data.robux) or 0))
	local step, steps = tonumber(data.step) or 1, tonumber(data.steps) or 1
	setText(view.step, if step >= steps then "TODAY'S TOP PRICE" else "EACH RESTORE TODAY COSTS MORE")
	local fresh = not view.backdrop.Visible
	view.backdrop.Visible = true
	LobbyPace.SetBusy(GUI_NAME, true)
	if fresh then
		animateIn(view, streak)
		Sfx.Play("Reveal_Chime")
	end
	local expiresAt = tonumber(data.expiresAt) or 0
	local started = os.clock()
	showJanitor:Add(RunService.Heartbeat:Connect(function(dt: number)
		local left = expiresAt - os.time()
		if left <= 0 then
			hide()
			return
		end
		local now = os.clock()
		setText(view.timer, `{Format.ClockLong(left)} LEFT`)
		if view.timer then
			-- The last minute flashes red.
			local hurry = left <= HURRY_SECONDS and math.sin(now * 8) > 0
			view.timer.TextColor3 = if hurry then HURRY_COLOR else view.timerColor
		end
		if view.rays then
			view.rays.Rotation = (view.rays.Rotation + dt * RAYS_DEGREES_PER_SECOND) % 360
		end
		local pulse = view.flame and view.flame:FindFirstChild("Pulse")
		if pulse and pulse:IsA("UIScale") then
			-- A flicker, not a steady beat.
			pulse.Scale = 1 + (math.sin(now * 6) * 0.6 + math.sin(now * 13.7) * 0.4) * FLAME_PULSE
		end
		if now - started > BUTTON_DELAY + 0.6 then
			for index, button in view.buttons do
				scaleOf(button).Scale = 1 + math.sin(now * 3 + index * 1.4) * BUTTON_BREATHE
			end
		end
	end), "Disconnect")
end

-- Dropped if the offer runs out or a newer one replaces it first.
local function awaitTurn(data: { [string]: any }, token: number)
	task.wait(SHOW_DELAY)
	while token == offerToken and os.time() < data.expiresAt do
		if LobbyPace.Ready(MOMENT) then
			LobbyPace.Shown(MOMENT)
			show(data, token)
			return
		end
		task.wait(TURN_POLL_SECONDS)
	end
end

local function onOffer(data: any)
	if type(data) ~= "table" then
		return
	end
	if data.closed == true then
		hide()
		return
	end
	if type(data.streak) ~= "number" or type(data.expiresAt) ~= "number" then
		return
	end
	-- A fresh offer waits for the results screen; one already showing just takes the new prices.
	local showing = ui ~= nil and (ui :: Ui).backdrop.Visible
	offerToken += 1
	local token = offerToken
	showJanitor:Cleanup()
	if showing then
		show(data, token)
	else
		task.spawn(awaitTurn, data, token)
	end
end

local function connect(root: Instance, name: string, onClick: () -> ())
	local button = root:FindFirstChild(name, true)
	if button and button:IsA("GuiButton") then
		janitor:Add(button.Activated:Connect(onClick), "Disconnect")
	end
end

local function bind(gui: Instance)
	local backdrop = gui:FindFirstChild("Backdrop")
	local window = backdrop and backdrop:FindFirstChild("Window")
	if not backdrop or not backdrop:IsA("GuiObject") or not window or not window:IsA("GuiObject") then
		log:WarnOnce("Window", "%s/Backdrop/Window is missing; the streak save offer is not bound", GUI_NAME)
		return
	end
	backdrop.Visible = false
	local flame = window:FindFirstChild("flame")
	local rays = window:FindFirstChild("rays")
	local timer = text(window, "timer_text")
	local buttons: { GuiObject } = {}
	for _, name in { "medal_button", "robux_button" } do
		local button = window:FindFirstChild(name)
		if button and button:IsA("GuiObject") then
			table.insert(buttons, button)
		end
	end
	local title = text(window, "title")
	if title then
		TextStyle.Apply(title, TITLE_STYLE)
	end
	ui = {
		backdrop = backdrop,
		window = window,
		home = window.Position,
		pop = window:FindFirstChild("Pop") :: UIScale?,
		flame = if flame and flame:IsA("GuiObject") then flame else nil,
		rays = if rays and rays:IsA("GuiObject") then rays else nil,
		buttons = buttons,
		timerColor = if timer then timer.TextColor3 else Color3.new(1, 1, 1),
		streak = text(window, "streak_text"),
		message = text(window, "message_text"),
		timer = timer,
		medals = text(window:FindFirstChild("medal_button") or window, "price_text"),
		robux = text(window:FindFirstChild("robux_button") or window, "price_text"),
		step = text(window, "step_text"),
	}
	connect(window, "medal_button", function()
		RestoreStreakWithMedals:Fire({})
		hide()
	end)
	connect(window, "robux_button", function()
		PromptProduct:Fire({ kind = "streakSave" })
		hide()
	end)
	connect(window, "Skip", hide)
end

function StreakSaveController:Init() end

function StreakSaveController:Start()
	janitor:Add(showJanitor, "Destroy")
	bind(ClientReady.WaitForGui(GUI_NAME))
	janitor:Add(StreakSaveOffer.OnClientEvent:Connect(onOffer), "Disconnect")
end

return StreakSaveController
