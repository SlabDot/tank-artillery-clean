--!strict
local TweenService = game:GetService("TweenService")

local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local HudStyle = require("./HudStyle")
local UiFocus = require("../../Core/Ui/UiFocus")

local Motion = HudStyle.Motion

local HudFx = {}

local homes: { [GuiObject]: UDim2 } = {}
local shakeTokens: { [GuiObject]: number } = {}
local scaleFactors: { [GuiObject]: { [string]: NumberValue } } = {}
-- Each counting label's latest format, so a count started before a max changed still ends on the new one.
local countFormats: { [TextLabel]: (number) -> string } = setmetatable({}, { __mode = "k" }) :: any

-- Roblox applies only one UIScale per object, so every effect is a factor multiplied into a single shared one.
function HudFx.Factor(target: GuiObject, name: string): NumberValue
	local factors = scaleFactors[target]
	if not factors then
		local newFactors: { [string]: NumberValue } = {}
		factors = newFactors
		scaleFactors[target] = newFactors
		target.Destroying:Once(function()
			scaleFactors[target] = nil
		end)
	end
	local existing = factors[name]
	if existing then
		return existing
	end
	local scale = target:FindFirstChild("FxScale")
	if not scale or not scale:IsA("UIScale") then
		scale = UiTheme.New("UIScale", { Name = "FxScale" }, target)
	end
	local shared = scale :: UIScale
	local factor = Instance.new("NumberValue")
	factor.Name = name
	factor.Value = 1
	factor.Parent = shared
	factors[name] = factor
	factor.Changed:Connect(function()
		local product = 1
		for _, other in factors do
			product *= other.Value
		end
		shared.Scale = product
	end)
	return factor
end

local function scaleOf(target: GuiObject, name: string): NumberValue
	return HudFx.Factor(target, name)
end

function HudFx.Remember(target: GuiObject)
	homes[target] = homes[target] or target.Position
end

-- Slides a remembered element from an offset back to its authored position.
function HudFx.SlideIn(target: GuiObject, from: UDim2, delay: number)
	HudFx.Remember(target)
	local home = homes[target]
	target.Position = home + from
	task.delay(delay, function()
		-- A panel that opened during the entrance (the round's first weapon roll) keeps the HUD out of the way.
		if UiFocus.IsFocused() then
			return
		end
		UiTheme.Tween(target, Motion.SlideSeconds, { Position = home }, Enum.EasingStyle.Back)
	end)
end

function HudFx.Pop(target: GuiObject, from: number, delay: number?)
	local scale = scaleOf(target, "FxPop")
	scale.Value = from
	task.delay(delay or 0, function()
		UiTheme.Tween(scale, Motion.PopSeconds, { Value = 1 }, Enum.EasingStyle.Back)
	end)
end

function HudFx.Punch(target: GuiObject, amount: number)
	local scale = scaleOf(target, "FxPunch")
	scale.Value = amount
	UiTheme.Tween(scale, Motion.PunchSeconds, { Value = 1 }, Enum.EasingStyle.Back)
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
	local icons: { { image: ImageLabel, scale: NumberValue } } = {}
	for _, child in body:GetChildren() do
		if child:IsA("ImageLabel") and string.find(string.lower(child.Name), "icon") then
			table.insert(icons, { image = child, scale = scaleOf(child, "FxIcon") })
		end
	end
	button.MouseEnter:Connect(function()
		UiTheme.Tween(scale, Motion.HoverSeconds, { Value = Motion.HoverScale })
		for _, icon in icons do
			UiTheme.Tween(icon.scale, Motion.IconSeconds, { Value = Motion.IconScale }, Enum.EasingStyle.Back)
			UiTheme.Tween(icon.image, Motion.IconSeconds, { Rotation = Motion.IconTilt }, Enum.EasingStyle.Back)
		end
	end)
	button.MouseLeave:Connect(function()
		UiTheme.Tween(scale, Motion.HoverSeconds, { Value = 1 })
		for _, icon in icons do
			UiTheme.Tween(icon.scale, Motion.HoverSeconds, { Value = 1 })
			UiTheme.Tween(icon.image, Motion.HoverSeconds, { Rotation = 0 })
		end
	end)
end

-- Rolls a number label from its current value to `target`, so changes read as a count instead of a jump.
function HudFx.CountTo(label: TextLabel, target: number, format: (number) -> string)
	countFormats[label] = format
	local counter = label:FindFirstChild("FxCount")
	if not counter or not counter:IsA("NumberValue") then
		local value = Instance.new("NumberValue")
		value.Name = "FxCount"
		value.Value = target
		value.Parent = label
		value.Changed:Connect(function(current: number)
			label.Text = (countFormats[label] or format)(math.floor(current + 0.5))
		end)
		label.Text = format(target)
		return
	end
	if counter.Value == target then
		label.Text = format(target)
		return
	end
	TweenService:Create(counter, TweenInfo.new(Motion.CountSeconds, Enum.EasingStyle.Quad), { Value = target }):Play()
end

return HudFx
