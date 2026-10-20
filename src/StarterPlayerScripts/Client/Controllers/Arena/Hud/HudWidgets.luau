--!strict
local TweenService = game:GetService("TweenService")

local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local HudState = require("./HudState")
local HudStyle = require("./HudStyle")
local HudFx = require("./HudFx")
local HudTypes = require("./HudTypes")

local Palette = HudStyle.Palette
local Timing = HudStyle.Timing

local HudWidgets = {}

local log = Log.new("HudWidgets")

function HudWidgets.SetText(label: TextLabel, text: string)
	if label.Text ~= text then
		label.Text = text
	end
end

function HudWidgets.Panel(
	parent: Instance,
	name: string,
	size: UDim2,
	position: UDim2?,
	color: Color3,
	radius: UDim
): Frame
	local frame = UiTheme.Frame(parent, size, position, color, name)
	frame.Active = true
	UiTheme.Corner(frame, radius)
	UiTheme.Stroke(frame, Palette.Black, 2, 0.35)
	UiTheme.Gradient(frame, Palette.White, Palette.PanelShade)
	return frame
end

function HudWidgets.Pulse(target: Instance, seconds: number, props: { [string]: any }): Tween
	local tween = TweenService:Create(
		target,
		TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		props
	)
	tween:Play()
	return tween
end

function HudWidgets.Find(parent: Instance, path: string): any
	local node: Instance? = parent
	for name in string.gmatch(path, "[^/]+") do
		node = node and node:FindFirstChild(name)
	end
	if not node then
		local guiPath = string.gsub(parent:GetFullName(), "^Players%.[^%.]+%.PlayerGui%.", "")
		local where = `{guiPath}/{path}`
		log:WarnOnce(where, "%s is missing; that part of the match HUD is skipped", where)
	end
	return node
end

function HudWidgets.Meter(maskHolder: Instance?, value: Instance?, chipHolder: Instance?): HudTypes.Meter?
	local mask = maskHolder and maskHolder:FindFirstChildOfClass("UIGradient")
	if not mask or not value or not value:IsA("TextLabel") then
		return nil
	end
	return { mask = mask, value = value, chip = chipHolder and chipHolder:FindFirstChildOfClass("UIGradient") }
end

function HudWidgets.SetFill(mask: UIGradient, fraction: number)
	local offset = Vector2.new(math.clamp(fraction, 0, 1) - HudStyle.MaskEdge, 0)
	UiTheme.Tween(mask, Timing.FillSeconds, { Offset = offset })
end

function HudWidgets.PressFeedback(button: GuiButton, target: GuiObject?)
	HudFx.Hover(button, target)
	local press = HudFx.Factor(target or button, "Press")
	button.MouseButton1Down:Connect(function()
		UiTheme.Tween(press, Timing.PressTime, { Value = Timing.PressScale })
	end)
	local function release()
		UiTheme.Tween(press, Timing.PressTime * 2, { Value = 1 })
	end
	button.MouseButton1Up:Connect(release)
	button.MouseLeave:Connect(release)
end

function HudWidgets.ReleaseAll()
	local current = HudState.handlers
	for _, key in HudState.holding do
		if current then
			current.hold(key, 0)
		end
	end
	table.clear(HudState.holding)
end

local function restingColor(): Color3
	return if HudState.controlsEnabled then Palette.White else Palette.DimImage
end

function HudWidgets.BindHold(button: GuiButton?, key: string, value: number)
	if not button then
		return
	end
	local holding = HudState.holding
	local function release()
		if holding[button] == nil then
			return
		end
		holding[button] = nil
		if button:IsA("ImageButton") then
			button.ImageColor3 = restingColor()
		end
		local current = HudState.handlers
		if current then
			current.hold(key, 0)
		end
	end
	button.MouseButton1Down:Connect(function()
		local current = HudState.handlers
		if not HudState.controlsEnabled or not current then
			return
		end
		holding[button] = key
		if button:IsA("ImageButton") then
			button.ImageColor3 = Palette.PressedImage
		end
		current.hold(key, value)
	end)
	button.MouseButton1Up:Connect(release)
	button.MouseLeave:Connect(release)
	button.InputEnded:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1 then
			release()
		end
	end)
	HudWidgets.PressFeedback(button)
	table.insert(HudState.controls, button)
end

function HudWidgets.SetControlsEnabled(enabled: boolean)
	HudState.controlsEnabled = enabled
	for _, button in HudState.controls do
		if button:IsA("ImageButton") then
			button.ImageColor3 = restingColor()
		end
	end
	for _, label in HudState.dimmables do
		label.TextTransparency = if enabled then 0 else 0.45
	end
	if not enabled then
		HudWidgets.ReleaseAll()
	end
end

return HudWidgets
