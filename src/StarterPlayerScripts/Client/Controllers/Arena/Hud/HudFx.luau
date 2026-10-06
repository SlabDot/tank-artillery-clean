--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudStyle = require(script.Parent.HudStyle)

local Motion = HudStyle.Motion

local HudFx = {}

local homes: { [GuiObject]: UDim2 } = {}
local shakeTokens: { [GuiObject]: number } = {}

local function scaleOf(target: GuiObject, name: string): UIScale
	local existing = target:FindFirstChild(name)
	if existing and existing:IsA("UIScale") then
		return existing
	end
	return UiTheme.New("UIScale", { Name = name }, target)
end

function HudFx.Remember(target: GuiObject)
	homes[target] = homes[target] or target.Position
end

function HudFx.SetHome(target: GuiObject, home: UDim2)
	homes[target] = home
end

-- Slides a remembered element from an offset back to its authored position.
function HudFx.SlideIn(target: GuiObject, from: UDim2, delay: number)
	HudFx.Remember(target)
	local home = homes[target]
	target.Position = home + from
	task.delay(delay, function()
		UiTheme.Tween(target, Motion.SlideSeconds, { Position = home }, Enum.EasingStyle.Back)
	end)
end

function HudFx.SlideOut(target: GuiObject, to: UDim2, onDone: (() -> ())?)
	HudFx.Remember(target)
	local tween = UiTheme.Tween(target, Motion.SlideOutSeconds, { Position = homes[target] + to })
	tween.Completed:Once(function(state)
		if state ~= Enum.PlaybackState.Completed then
			return
		end
		if onDone then
			onDone()
		end
		target.Position = homes[target]
	end)
end

function HudFx.Pop(target: GuiObject, from: number, delay: number?)
	local scale = scaleOf(target, "FxPop")
	scale.Scale = from
	task.delay(delay or 0, function()
		UiTheme.Tween(scale, Motion.PopSeconds, { Scale = 1 }, Enum.EasingStyle.Back)
	end)
end

function HudFx.Punch(target: GuiObject, amount: number)
	local scale = scaleOf(target, "FxPunch")
	scale.Scale = amount
	UiTheme.Tween(scale, Motion.PunchSeconds, { Scale = 1 }, Enum.EasingStyle.Back)
end

function HudFx.Shake(target: GuiObject, strength: number)
	HudFx.Remember(target)
	local token = (shakeTokens[target] or 0) + 1
	shakeTokens[target] = token
	local home = homes[target]
	task.spawn(function()
		for step = Motion.ShakeSteps, 1, -1 do
			if shakeTokens[target] ~= token then
				return
			end
			local reach = strength * step / Motion.ShakeSteps
			target.Position = home + UDim2.fromOffset(math.random(-reach, reach), math.random(-reach, reach) // 2)
			task.wait(Motion.ShakeStepSeconds)
		end
		if shakeTokens[target] == token then
			target.Position = home
		end
	end)
end

-- Rotation, unlike Position, survives a parent UIListLayout, so cards in a layout wiggle instead of shaking.
function HudFx.Wiggle(target: GuiObject, degrees: number)
	local token = (shakeTokens[target] or 0) + 1
	shakeTokens[target] = token
	task.spawn(function()
		for step = Motion.ShakeSteps, 1, -1 do
			if shakeTokens[target] ~= token then
				return
			end
			target.Rotation = (if step % 2 == 0 then 1 else -1) * degrees * step / Motion.ShakeSteps
			task.wait(Motion.ShakeStepSeconds)
		end
		if shakeTokens[target] == token then
			target.Rotation = 0
		end
	end)
end

function HudFx.Flash(label: TextLabel, color: Color3, restColor: Color3?)
	local rest = restColor or label:GetAttribute("FxColor")
	if typeof(rest) ~= "Color3" then
		rest = label.TextColor3
		label:SetAttribute("FxColor", rest)
	end
	label.TextColor3 = color
	UiTheme.Tween(label, Motion.FlashSeconds, { TextColor3 = rest })
end

-- Grows `target` (the button itself by default) and pops and tilts any "*icon*" image inside it.
function HudFx.Hover(button: GuiButton, target: GuiObject?)
	local body = target or button
	local scale = scaleOf(body, "FxHover")
	local icons: { { image: ImageLabel, scale: UIScale } } = {}
	for _, child in body:GetChildren() do
		if child:IsA("ImageLabel") and string.find(string.lower(child.Name), "icon") then
			table.insert(icons, { image = child, scale = scaleOf(child, "FxIcon") })
		end
	end
	button.MouseEnter:Connect(function()
		UiTheme.Tween(scale, Motion.HoverSeconds, { Scale = Motion.HoverScale })
		for _, icon in icons do
			UiTheme.Tween(icon.scale, Motion.IconSeconds, { Scale = Motion.IconScale }, Enum.EasingStyle.Back)
			UiTheme.Tween(icon.image, Motion.IconSeconds, { Rotation = Motion.IconTilt }, Enum.EasingStyle.Back)
		end
	end)
	button.MouseLeave:Connect(function()
		UiTheme.Tween(scale, Motion.HoverSeconds, { Scale = 1 })
		for _, icon in icons do
			UiTheme.Tween(icon.scale, Motion.HoverSeconds, { Scale = 1 })
			UiTheme.Tween(icon.image, Motion.HoverSeconds, { Rotation = 0 })
		end
	end)
end

-- Rolls a number label from its current value to `target`, so changes read as a count instead of a jump.
function HudFx.CountTo(label: TextLabel, target: number, format: (number) -> string)
	local counter = label:FindFirstChild("FxCount")
	if not counter then
		local value = Instance.new("NumberValue")
		value.Name = "FxCount"
		value.Value = target
		value.Parent = label
		value.Changed:Connect(function(current: number)
			label.Text = format(math.floor(current + 0.5))
		end)
		label.Text = format(target)
		return
	end
	TweenService:Create(counter, TweenInfo.new(Motion.CountSeconds, Enum.EasingStyle.Quad), { Value = target }):Play()
end

return HudFx
