--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local REFERENCE_WIDTH = 1000
local REFERENCE_HEIGHT = 600
local MIN_SCALE = 0.6
local MAX_SCALE = 1.35
local PRESS_SCALE = 0.94
local PRESS_TIME = 0.08

local UiTheme = {}

UiTheme.Font = Enum.Font.GothamBold
UiTheme.BodyFont = Enum.Font.GothamMedium
UiTheme.TitleFont = Enum.Font.FredokaOne
UiTheme.Radius = UDim.new(0, 10)
UiTheme.SmallRadius = UDim.new(0, 7)

UiTheme.Colors = {
	Ink = Color3.fromRGB(18, 22, 32),
	Panel = Color3.fromRGB(28, 34, 48),
	PanelLight = Color3.fromRGB(42, 50, 68),
	Stroke = Color3.fromRGB(86, 98, 128),
	Text = Color3.fromRGB(245, 247, 252),
	Muted = Color3.fromRGB(165, 174, 194),
	Accent = Color3.fromRGB(255, 200, 70),
	Good = Color3.fromRGB(86, 190, 110),
	Bad = Color3.fromRGB(214, 78, 70),
	Neutral = Color3.fromRGB(70, 80, 104),
	Blue = Color3.fromRGB(86, 140, 220),
	Red = Color3.fromRGB(220, 96, 86),
}

UiTheme.SeatColors = {
	Color3.fromRGB(86, 140, 220),
	Color3.fromRGB(220, 96, 86),
	Color3.fromRGB(235, 190, 80),
	Color3.fromRGB(110, 190, 120),
}

export type ButtonOptions = {
	text: string?,
	color: Color3?,
	size: UDim2?,
	position: UDim2?,
	anchor: Vector2?,
	textSize: number?,
	name: string?,
	layoutOrder: number?,
	onClick: (() -> ())?,
}

export type LabelOptions = {
	text: string?,
	size: UDim2?,
	position: UDim2?,
	anchor: Vector2?,
	textSize: number?,
	color: Color3?,
	font: Enum.Font?,
	align: Enum.TextXAlignment?,
	valign: Enum.TextYAlignment?,
	name: string?,
	wrap: boolean?,
	layoutOrder: number?,
}

export type Bar = { root: Frame, fill: Frame, label: TextLabel }

export type RowOptions = {
	title: string,
	detail: string?,
	badge: string?,
	badgeColor: Color3?,
	action: { text: string, color: Color3, enabled: boolean?, onClick: (() -> ())? }?,
	accent: Color3?,
	layoutOrder: number?,
}

export type Tabs = { root: Frame, Set: (items: { { id: string, label: string } }, selected: string?) -> (), Select: (id: string) -> () }

export type Window = { backdrop: Frame, window: Frame, body: Frame, title: TextLabel, close: TextButton }

local scales: { UIScale } = {}
local scaleHooked = false

function UiTheme.New(className: string, props: { [string]: any }?, parent: Instance?): any
	local instance = Instance.new(className)
	if props then
		for key, value in props do
			(instance :: any)[key] = value
		end
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

function UiTheme.Tween(instance: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle?): Tween
	local tween = TweenService:Create(
		instance,
		TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		props
	)
	tween:Play()
	return tween
end

function UiTheme.Corner(parent: Instance, radius: UDim?): UICorner
	return UiTheme.New("UICorner", { CornerRadius = radius or UiTheme.Radius }, parent)
end

function UiTheme.Stroke(parent: Instance, color: Color3?, thickness: number?, transparency: number?): UIStroke
	return UiTheme.New("UIStroke", {
		Color = color or UiTheme.Colors.Stroke,
		Thickness = thickness or 1.5,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

function UiTheme.Gradient(parent: Instance, top: Color3, bottom: Color3): UIGradient
	return UiTheme.New("UIGradient", { Color = ColorSequence.new(top, bottom), Rotation = 90 }, parent)
end

function UiTheme.Padding(parent: Instance, pixels: number): UIPadding
	local pad = UDim.new(0, pixels)
	return UiTheme.New("UIPadding", {
		PaddingLeft = pad,
		PaddingRight = pad,
		PaddingTop = pad,
		PaddingBottom = pad,
	}, parent)
end

local function currentScale(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 1
	end
	local view = camera.ViewportSize
	return math.clamp(math.min(view.X / REFERENCE_WIDTH, view.Y / REFERENCE_HEIGHT), MIN_SCALE, MAX_SCALE)
end

local function applyScales()
	local value = currentScale()
	for _, scale in scales do
		scale.Scale = value
	end
end

local function hookScale()
	if scaleHooked then
		return
	end
	scaleHooked = true
	local function watch()
		local camera = Workspace.CurrentCamera
		if camera then
			camera:GetPropertyChangedSignal("ViewportSize"):Connect(applyScales)
		end
		applyScales()
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watch)
	watch()
end

function UiTheme.BindScale(target: GuiObject): UIScale
	local scale = UiTheme.New("UIScale", { Name = "ViewScale", Scale = currentScale() }, target)
	table.insert(scales, scale)
	scale.Destroying:Once(function()
		local index = table.find(scales, scale)
		if index then
			table.remove(scales, index)
		end
	end)
	hookScale()
	return scale
end

function UiTheme.Screen(name: string, displayOrder: number, ignoreInset: boolean?): ScreenGui
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild(name)
	if existing then
		existing:Destroy()
	end
	return UiTheme.New("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		DisplayOrder = displayOrder,
		IgnoreGuiInset = ignoreInset == true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)
end

function UiTheme.Frame(parent: Instance, size: UDim2, position: UDim2?, color: Color3?, name: string?): Frame
	return UiTheme.New("Frame", {
		Name = name or "Frame",
		Size = size,
		Position = position or UDim2.new(),
		BackgroundColor3 = color or UiTheme.Colors.Panel,
		BorderSizePixel = 0,
	}, parent)
end

function UiTheme.Card(parent: Instance, size: UDim2, position: UDim2?, name: string?): Frame
	local card = UiTheme.Frame(parent, size, position, UiTheme.Colors.Panel, name)
	UiTheme.Corner(card)
	UiTheme.Stroke(card, UiTheme.Colors.Stroke, 1.5, 0.35)
	UiTheme.Gradient(card, UiTheme.Colors.PanelLight, UiTheme.Colors.Panel)
	return card
end

function UiTheme.Label(parent: Instance, options: LabelOptions): TextLabel
	return UiTheme.New("TextLabel", {
		Name = options.name or "Label",
		BackgroundTransparency = 1,
		Size = options.size or UDim2.fromScale(1, 1),
		Position = options.position or UDim2.new(),
		AnchorPoint = options.anchor or Vector2.zero,
		Font = options.font or UiTheme.Font,
		TextSize = options.textSize or 16,
		TextColor3 = options.color or UiTheme.Colors.Text,
		TextXAlignment = options.align or Enum.TextXAlignment.Center,
		TextYAlignment = options.valign or Enum.TextYAlignment.Center,
		TextWrapped = options.wrap == true,
		TextTruncate = if options.wrap == true then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd,
		LayoutOrder = options.layoutOrder or 0,
		Text = options.text or "",
	}, parent)
end

function UiTheme.SetButton(button: TextButton, text: string, color: Color3, enabled: boolean?)
	local active = enabled ~= false
	button.Text = text
	button.BackgroundColor3 = if active then color else UiTheme.Colors.Neutral
	button.TextTransparency = if active then 0 else 0.35
	button.Active = active
	button.AutoButtonColor = false
	button:SetAttribute("Enabled", active)
end

function UiTheme.Button(parent: Instance, options: ButtonOptions): TextButton
	local button: TextButton = UiTheme.New("TextButton", {
		Name = options.name or "Button",
		Size = options.size or UDim2.fromOffset(120, 44),
		Position = options.position or UDim2.new(),
		AnchorPoint = options.anchor or Vector2.zero,
		BackgroundColor3 = options.color or UiTheme.Colors.Blue,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = UiTheme.Font,
		TextSize = options.textSize or 18,
		TextColor3 = UiTheme.Colors.Text,
		TextTruncate = Enum.TextTruncate.AtEnd,
		LayoutOrder = options.layoutOrder or 0,
		Text = options.text or "",
	}, parent)
	UiTheme.Corner(button, UiTheme.SmallRadius)
	UiTheme.Stroke(button, Color3.new(0, 0, 0), 1.5, 0.6)
	UiTheme.Gradient(button, Color3.new(1, 1, 1), Color3.fromRGB(200, 200, 210))
	button:SetAttribute("Enabled", true)

	local press = UiTheme.New("UIScale", { Name = "Press" }, button)
	button.MouseButton1Down:Connect(function()
		UiTheme.Tween(press, PRESS_TIME, { Scale = PRESS_SCALE })
	end)
	local function release()
		UiTheme.Tween(press, PRESS_TIME * 2, { Scale = 1 })
	end
	button.MouseButton1Up:Connect(release)
	button.MouseLeave:Connect(release)

	local onClick = options.onClick
	if onClick then
		button.Activated:Connect(function()
			if button:GetAttribute("Enabled") == false then
				return
			end
			onClick()
		end)
	end
	return button
end

function UiTheme.Bar(parent: Instance, color: Color3, size: UDim2, position: UDim2?): Bar
	local root = UiTheme.Frame(parent, size, position, UiTheme.Colors.Ink, "Bar")
	UiTheme.Corner(root, UDim.new(0.5, 0))
	UiTheme.Stroke(root, Color3.new(0, 0, 0), 1.5, 0.55)
	local fill = UiTheme.Frame(root, UDim2.fromScale(1, 1), nil, color, "Fill")
	UiTheme.Corner(fill, UDim.new(0.5, 0))
	UiTheme.Gradient(fill, Color3.new(1, 1, 1), Color3.fromRGB(190, 190, 200))
	local label = UiTheme.Label(root, { name = "Text", textSize = 12, font = UiTheme.Font })
	label.ZIndex = 3
	return { root = root, fill = fill, label = label }
end

function UiTheme.SetBar(bar: Bar, fraction: number, text: string?)
	bar.fill.Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1)
	if text ~= nil then
		bar.label.Text = text
	end
end

function UiTheme.List(parent: Instance, padding: number?, position: UDim2?, size: UDim2?): ScrollingFrame
	local scroller: ScrollingFrame = UiTheme.New("ScrollingFrame", {
		Name = "List",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = size or UDim2.fromScale(1, 1),
		Position = position or UDim2.new(),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 5,
		ScrollBarImageColor3 = UiTheme.Colors.Stroke,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ClipsDescendants = true,
	}, parent)
	UiTheme.New("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, padding or 8),
	}, scroller)
	UiTheme.New("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 4) }, scroller)
	return scroller
end

function UiTheme.ClearChildren(parent: Instance)
	for _, child in parent:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

function UiTheme.Window(parent: Instance, title: string, size: Vector2, onClose: () -> ()): Window
	local backdrop = UiTheme.Frame(parent, UDim2.fromScale(1, 1), nil, Color3.new(0, 0, 0), "Backdrop")
	backdrop.BackgroundTransparency = 0.45
	backdrop.Visible = false
	backdrop.Active = true

	local window = UiTheme.Card(backdrop, UDim2.fromOffset(size.X, size.Y), UDim2.fromScale(0.5, 0.5), "Window")
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	UiTheme.BindScale(window)

	local titleLabel = UiTheme.Label(window, {
		name = "Title",
		text = title,
		size = UDim2.new(1, -80, 0, 44),
		position = UDim2.fromOffset(16, 4),
		textSize = 24,
		font = UiTheme.TitleFont,
		align = Enum.TextXAlignment.Left,
		color = UiTheme.Colors.Accent,
	})

	local close = UiTheme.Button(window, {
		name = "Close",
		text = "X",
		color = UiTheme.Colors.Bad,
		size = UDim2.fromOffset(40, 34),
		position = UDim2.new(1, -10, 0, 8),
		anchor = Vector2.new(1, 0),
		textSize = 18,
		onClick = onClose,
	})

	local rule = UiTheme.Frame(window, UDim2.new(1, -24, 0, 2), UDim2.fromOffset(12, 50), UiTheme.Colors.Stroke, "Rule")
	rule.BackgroundTransparency = 0.5

	local body = UiTheme.Frame(window, UDim2.new(1, -24, 1, -66), UDim2.fromOffset(12, 58), nil, "Body")
	body.BackgroundTransparency = 1

	return { backdrop = backdrop, window = window, body = body, title = titleLabel, close = close }
end

function UiTheme.Switch(parent: Instance, on: boolean, onClick: () -> ()): TextButton
	local track = UiTheme.New("TextButton", {
		Name = "Switch",
		Text = "",
		AutoButtonColor = false,
		Size = UDim2.fromOffset(58, 30),
		BackgroundColor3 = if on then UiTheme.Colors.Good else UiTheme.Colors.Neutral,
		BorderSizePixel = 0,
	}, parent)
	UiTheme.Corner(track, UDim.new(0.5, 0))
	local knob = UiTheme.Frame(track, UDim2.fromOffset(24, 24), nil, Color3.new(1, 1, 1), "Knob")
	knob.AnchorPoint = Vector2.new(0, 0.5)
	knob.Position = if on then UDim2.new(1, -27, 0.5, 0) else UDim2.new(0, 3, 0.5, 0)
	UiTheme.Corner(knob, UDim.new(0.5, 0))
	track.Activated:Connect(onClick)
	return track
end

function UiTheme.SetSwitch(track: TextButton, on: boolean)
	local knob = track:FindFirstChild("Knob")
	UiTheme.Tween(track, 0.12, { BackgroundColor3 = if on then UiTheme.Colors.Good else UiTheme.Colors.Neutral })
	if knob and knob:IsA("GuiObject") then
		UiTheme.Tween(knob, 0.12, { Position = if on then UDim2.new(1, -27, 0.5, 0) else UDim2.new(0, 3, 0.5, 0) })
	end
end

function UiTheme.Row(parent: Instance, options: RowOptions): Frame
	local row = UiTheme.Frame(parent, UDim2.new(1, 0, 0, 64), nil, UiTheme.Colors.Ink, "Row")
	row.BackgroundTransparency = 0.35
	row.LayoutOrder = options.layoutOrder or 0
	UiTheme.Corner(row)
	if options.accent then
		local strip = UiTheme.Frame(row, UDim2.new(0, 5, 1, -14), UDim2.fromOffset(6, 7), options.accent, "Accent")
		UiTheme.Corner(strip, UDim.new(0.5, 0))
	end
	local left = if options.accent then 20 else 12
	UiTheme.Label(row, {
		name = "Title",
		text = options.title,
		size = UDim2.new(1, -left - 150, 0, 26),
		position = UDim2.fromOffset(left, 8),
		textSize = 18,
		align = Enum.TextXAlignment.Left,
	})
	UiTheme.Label(row, {
		name = "Detail",
		text = options.detail or "",
		size = UDim2.new(1, -left - 150, 0, 22),
		position = UDim2.fromOffset(left, 34),
		textSize = 13,
		font = UiTheme.BodyFont,
		color = UiTheme.Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	local action = options.action
	if action then
		UiTheme.Button(row, {
			name = "Action",
			text = action.text,
			color = action.color,
			size = UDim2.fromOffset(132, 40),
			position = UDim2.new(1, -10, 0.5, 0),
			anchor = Vector2.new(1, 0.5),
			textSize = 15,
			onClick = action.onClick,
		})
		local button = row:FindFirstChild("Action") :: TextButton
		UiTheme.SetButton(button, action.text, action.color, action.enabled)
	elseif options.badge then
		local badge = UiTheme.Label(row, {
			name = "Badge",
			text = options.badge,
			size = UDim2.fromOffset(110, 30),
			position = UDim2.new(1, -12, 0.5, 0),
			anchor = Vector2.new(1, 0.5),
			textSize = 15,
			color = UiTheme.Colors.Text,
		})
		badge.BackgroundTransparency = 0
		badge.BackgroundColor3 = options.badgeColor or UiTheme.Colors.Good
		UiTheme.Corner(badge, UDim.new(0.5, 0))
	end
	return row
end

function UiTheme.Tabs(parent: Instance, onSelect: (id: string) -> ()): Tabs
	local root = UiTheme.Frame(parent, UDim2.new(1, 0, 0, 38), nil, nil, "Tabs")
	root.BackgroundTransparency = 1
	UiTheme.New("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
	}, root)
	local buttons: { [string]: TextButton } = {}

	local function choose(id: string)
		for buttonId, button in buttons do
			local active = buttonId == id
			UiTheme.SetButton(button, button.Text, if active then UiTheme.Colors.Accent else UiTheme.Colors.Neutral)
			button.TextColor3 = if active then UiTheme.Colors.Ink else UiTheme.Colors.Text
		end
	end

	local function set(items: { { id: string, label: string } }, selected: string?)
		for _, button in buttons do
			button:Destroy()
		end
		table.clear(buttons)
		for index, item in items do
			local id = item.id
			buttons[id] = UiTheme.Button(root, {
				name = id,
				text = item.label,
				size = UDim2.fromOffset(112, 36),
				textSize = 15,
				layoutOrder = index,
				onClick = function()
					choose(id)
					onSelect(id)
				end,
			})
		end
		if selected then
			choose(selected)
		end
	end

	return { root = root, Set = set, Select = choose }
end

function UiTheme.SeatColor(index: number): Color3
	return UiTheme.SeatColors[(index - 1) % #UiTheme.SeatColors + 1]
end

function UiTheme.TeamColor(team: number?, seatIndex: number): Color3
	if team == 1 then
		return UiTheme.Colors.Blue
	elseif team == 2 then
		return UiTheme.Colors.Red
	end
	return UiTheme.SeatColor(seatIndex)
end

return UiTheme
