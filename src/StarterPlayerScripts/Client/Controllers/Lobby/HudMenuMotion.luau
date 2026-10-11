--!strict
local TweenService = game:GetService("TweenService")

local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local MENUS = { "buttons_1_frame", "buttons_2_frame" }
local CASCADE_STEP = 0.06
local CASCADE_ICON_DELAY = 0.12
local CASCADE_ICON_SECONDS = 0.35
local CASCADE_ICON_SPIN = -25
local ICON_HOVER_SCALE = 1.18
local ICON_HOVER_TILT = -10
local ICON_PRESS_SCALE = 0.88
local ICON_SECONDS = 0.18
local WAVE_EVERY = 7
local WAVE_STEP = 0.09
local WAVE_TILTS = { 12, -9, 5, 0 }
local WAVE_TILT_SECONDS = 0.09
local WAVE_LIFT = 1.12

type Entry = { button: GuiButton, icon: GuiObject?, scale: UIScale?, hovered: boolean }

local HudMenuMotion = {}

local function tween(target: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle?)
	TweenService:Create(target, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad), props):Play()
end

local function iconOf(button: GuiButton): GuiObject?
	local icon = button:FindFirstChild("menu_icon") or button:FindFirstChildOfClass("ImageLabel")
	return if icon and icon:IsA("GuiObject") then icon else nil
end

local function collect(hud: Instance): { Entry }
	local entries: { Entry } = {}
	for _, name in MENUS do
		local menu = hud:FindFirstChild(name, true)
		if not menu then
			continue
		end
		for _, button in menu:GetChildren() do
			if not button:IsA("GuiButton") then
				continue
			end
			local icon = iconOf(button)
			local scale: UIScale? = nil
			if icon then
				local made = Instance.new("UIScale")
				made.Name = "IconMotion"
				made.Parent = icon
				scale = made
			end
			table.insert(entries, { button = button, icon = icon, scale = scale, hovered = false })
		end
	end
	return entries
end

local function settleIcon(entry: Entry, pressed: boolean)
	local icon, scale = entry.icon, entry.scale
	if not icon or not scale then
		return
	end
	local size = if pressed then ICON_PRESS_SCALE elseif entry.hovered then ICON_HOVER_SCALE else 1
	local style = if pressed then Enum.EasingStyle.Quad else Enum.EasingStyle.Back
	tween(scale, ICON_SECONDS, { Scale = size }, style)
	tween(icon, ICON_SECONDS, { Rotation = if entry.hovered then ICON_HOVER_TILT else 0 }, style)
end

local function wiggle(entry: Entry)
	local icon, scale = entry.icon, entry.scale
	if not icon or not scale or entry.hovered then
		return
	end
	tween(scale, WAVE_TILT_SECONDS * 2, { Scale = WAVE_LIFT }, Enum.EasingStyle.Back)
	for index, angle in WAVE_TILTS do
		task.delay((index - 1) * WAVE_TILT_SECONDS, function()
			if not entry.hovered then
				tween(icon, WAVE_TILT_SECONDS, { Rotation = angle })
			end
		end)
	end
	task.delay(#WAVE_TILTS * WAVE_TILT_SECONDS, function()
		if not entry.hovered then
			tween(scale, ICON_SECONDS, { Scale = 1 })
		end
	end)
end

local function visibleInOrder(entries: { Entry }): { Entry }
	local shown = {}
	for _, entry in entries do
		if entry.button.Visible then
			table.insert(shown, entry)
		end
	end
	table.sort(shown, function(a, b)
		return a.button.AbsolutePosition.Y < b.button.AbsolutePosition.Y
	end)
	return shown
end

-- Binds the left menu's buttons. Returns the entrance cascade and the stop function.
function HudMenuMotion.Bind(hud: GuiObject): (() -> (), () -> ())
	local entries = collect(hud)
	local connections: { RBXScriptConnection } = {}
	for _, entry in entries do
		local button = entry.button
		table.insert(connections, button.MouseEnter:Connect(function()
			entry.hovered = true
			settleIcon(entry, false)
		end))
		table.insert(connections, button.MouseLeave:Connect(function()
			entry.hovered = false
			settleIcon(entry, false)
		end))
		table.insert(connections, button.MouseButton1Down:Connect(function()
			settleIcon(entry, true)
		end))
		table.insert(connections, button.MouseButton1Up:Connect(function()
			settleIcon(entry, false)
		end))
	end

	local running = true
	task.spawn(function()
		while running do
			task.wait(WAVE_EVERY)
			if running and hud.Visible then
				for index, entry in visibleInOrder(entries) do
					task.delay((index - 1) * WAVE_STEP, wiggle, entry)
				end
			end
		end
	end)

	local function cascade()
		local shown = visibleInOrder(entries)
		local buttons: { GuiObject } = {}
		for index, entry in shown do
			table.insert(buttons, entry.button)
			local icon, scale = entry.icon, entry.scale
			if icon and scale then
				scale.Scale = 0
				icon.Rotation = CASCADE_ICON_SPIN
				task.delay(CASCADE_ICON_DELAY + (index - 1) * CASCADE_STEP, function()
					local size = if entry.hovered then ICON_HOVER_SCALE else 1
					tween(scale, CASCADE_ICON_SECONDS, { Scale = size }, Enum.EasingStyle.Back)
					tween(icon, CASCADE_ICON_SECONDS, { Rotation = 0 }, Enum.EasingStyle.Back)
				end)
			end
		end
		UiMotion.Stagger(buttons)
	end

	local function stop()
		running = false
		for _, connection in connections do
			connection:Disconnect()
		end
	end

	return cascade, stop
end

return HudMenuMotion
