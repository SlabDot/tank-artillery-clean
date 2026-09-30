--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudState = require(script.Parent.HudState)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)

local Colors = UiTheme.Colors
local Palette = HudStyle.Palette
local Radius = HudStyle.Radius
local Timing = HudStyle.Timing
local Dock = HudStyle.Dock

local HudWidgets = {}

function HudWidgets.SetText(label: TextLabel, text: string)
	if label.Text ~= text then
		label.Text = text
	end
end

function HudWidgets.Gloss(parent: GuiObject, radius: UDim)
	local sheen = UiTheme.Frame(parent, UDim2.new(1, -6, 0.42, 0), UDim2.fromOffset(3, 2), Palette.White, "Gloss")
	sheen.BackgroundTransparency = 0.93
	UiTheme.Corner(sheen, radius)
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

function HudWidgets.Shadow(parent: Instance, size: UDim2, position: UDim2, radius: UDim)
	local frame = UiTheme.Frame(parent, size, position + UDim2.fromOffset(0, 4), Palette.Black, "Shadow")
	frame.BackgroundTransparency = 0.6
	frame.ZIndex = 0
	UiTheme.Corner(frame, radius)
end

function HudWidgets.TextStroke(label: TextLabel, thickness: number, transparency: number): UIStroke
	local stroke = UiTheme.Stroke(label, Palette.Black, thickness, transparency)
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	return stroke
end

function HudWidgets.FitText(label: TextLabel, maxSize: number)
	label.TextScaled = true
	UiTheme.New("UITextSizeConstraint", { MaxTextSize = maxSize, MinTextSize = 8 }, label)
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

function HudWidgets.MakeButton(parent: Instance, spec: HudTypes.ButtonSpec): HudTypes.Btn
	local button: TextButton = UiTheme.New("TextButton", {
		Name = spec.name,
		Text = "",
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Size = spec.size or UDim2.fromScale(1, 1),
		Position = spec.position or UDim2.new(),
		AnchorPoint = spec.anchor or Vector2.zero,
		BackgroundColor3 = spec.color,
	}, parent)
	UiTheme.Corner(button, Radius.Button)
	UiTheme.Gradient(button, Palette.White, Palette.ButtonShade)
	local stroke = UiTheme.Stroke(button, Palette.Black, 1.5, 0.45)
	HudWidgets.Gloss(button, Radius.Button)
	local hover = UiTheme.Frame(button, UDim2.fromScale(1, 1), nil, Palette.White, "Hover")
	hover.BackgroundTransparency = 1
	UiTheme.Corner(hover, Radius.Button)
	local label = UiTheme.Label(button, {
		name = "Text",
		text = spec.text,
		textSize = spec.textSize or 18,
		font = spec.font or UiTheme.Font,
	})
	label.ZIndex = 2
	HudWidgets.TextStroke(label, 1, 0.65)
	local press = UiTheme.New("UIScale", { Name = "Press" }, button)
	local btn: HudTypes.Btn = { button = button, label = label, stroke = stroke, color = spec.color, enabled = true }

	button.MouseEnter:Connect(function()
		if HudState.hoverEnabled and btn.enabled then
			hover.BackgroundTransparency = Timing.HoverTransparency
		end
	end)
	button.MouseLeave:Connect(function()
		hover.BackgroundTransparency = 1
		UiTheme.Tween(press, Timing.PressTime * 2, { Scale = 1 })
	end)
	button.MouseButton1Down:Connect(function()
		if btn.enabled then
			UiTheme.Tween(press, Timing.PressTime, { Scale = Timing.PressScale })
		end
	end)
	button.MouseButton1Up:Connect(function()
		UiTheme.Tween(press, Timing.PressTime * 2, { Scale = 1 })
	end)
	return btn
end

function HudWidgets.SetEnabled(btn: HudTypes.Btn, enabled: boolean, color: Color3?)
	btn.enabled = enabled
	btn.button.BackgroundColor3 = if enabled then color or btn.color else Palette.Disabled
	btn.label.TextTransparency = if enabled then 0 else Timing.DisabledText
end

function HudWidgets.OnClick(btn: HudTypes.Btn, callback: () -> ())
	btn.button.Activated:Connect(function()
		if btn.enabled then
			callback()
		end
	end)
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

function HudWidgets.HoldButton(parent: Instance, spec: HudTypes.ButtonSpec, key: string, value: number): HudTypes.Btn
	local btn = HudWidgets.MakeButton(parent, spec)
	local button = btn.button
	local holding = HudState.holding
	local function release()
		if holding[button] == nil then
			return
		end
		holding[button] = nil
		local current = HudState.handlers
		if current then
			current.hold(key, 0)
		end
	end
	button.MouseButton1Down:Connect(function()
		local current = HudState.handlers
		if not btn.enabled or not current then
			return
		end
		holding[button] = key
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
	table.insert(HudState.controls, btn)
	return btn
end

function HudWidgets.SetControlsEnabled(enabled: boolean)
	for _, btn in HudState.controls do
		HudWidgets.SetEnabled(btn, enabled)
	end
	for _, label in HudState.dimmables do
		label.TextTransparency = if enabled then 0 else 0.45
	end
	if not enabled then
		HudWidgets.ReleaseAll()
	end
end

function HudWidgets.Cell(parent: Instance, name: string, x: number, width: number, title: string): Frame
	local size = UDim2.fromOffset(width, Dock.CellHeight)
	local frame = UiTheme.Frame(parent, size, UDim2.fromOffset(x, Dock.Pad), Palette.Cell, name)
	UiTheme.Corner(frame, Radius.Cell)
	UiTheme.Stroke(frame, Palette.CellStroke, 1, 0.55)
	UiTheme.Gradient(frame, Color3.fromRGB(215, 220, 235), Palette.White)
	UiTheme.Label(frame, {
		name = "Header",
		text = title,
		size = UDim2.new(1, -16, 0, Dock.HeaderHeight),
		position = UDim2.fromOffset(8, 3),
		textSize = 11,
		font = Enum.Font.GothamBlack,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	return frame
end

function HudWidgets.ArrowSpec(name: string, text: string, left: boolean): HudTypes.ButtonSpec
	return {
		name = name,
		text = text,
		color = Palette.Button,
		size = UDim2.fromOffset(Dock.ArrowWidth, Dock.ContentHeight),
		position = if left
			then UDim2.fromOffset(Dock.SideInset, Dock.ContentY)
			else UDim2.new(1, -Dock.SideInset - Dock.ArrowWidth, 0, Dock.ContentY),
		textSize = 22,
	}
end

function HudWidgets.FootBar(parent: Frame, color: Color3): UiTheme.Bar
	local size = UDim2.new(1, -Dock.SideInset * 2, 0, Dock.FootHeight)
	local bar = UiTheme.Bar(parent, color, size, UDim2.fromOffset(Dock.SideInset, Dock.FootY))
	bar.label.Visible = false
	return bar
end

function HudWidgets.HealthColor(fraction: number): Color3
	if fraction <= HudStyle.Health.Low then
		return Palette.HealthLow
	end
	return if fraction <= HudStyle.Health.Warn then Palette.HealthWarn else Palette.Health
end

return HudWidgets
