--!strict
local TweenService = game:GetService("TweenService")

local Motion = require(script.Parent:WaitForChild("Motion"))

local PULSE_STRENGTH = 1.12
local STAMP_FROM = 1.5
local HOLD_SCALE = 1.16
local HOLD_BREATHE = 1.035
local HOLD_BREATHE_TIME = 0.9

local Emphasis = {}

local pulseTokens: { [GuiObject]: number } = {}
-- Weak keys: these run on list items that are destroyed and re-cloned on every rebuild.
local stampTokens: { [GuiObject]: number } = setmetatable({}, { __mode = "k" }) :: any
local holdTokens: { [GuiObject]: number } = setmetatable({}, { __mode = "k" }) :: any

function Emphasis.Pulse(obj: GuiObject?, strength: number?)
	if not (obj and obj:IsA("GuiObject")) then return end
	if Motion.IsReduced() then return end

	local uiScale, base = Motion.ScaleOf(obj)
	local token = (pulseTokens[obj] or 0) + 1
	pulseTokens[obj] = token

	local up = TweenService:Create(uiScale,
		TweenInfo.new(0.10, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Scale = base * (strength or PULSE_STRENGTH) })
	up:Play()
	up.Completed:Once(function()
		if pulseTokens[obj] ~= token then return end
		TweenService:Create(uiScale, TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = base }):Play()
	end)
end

function Emphasis.Stamp(obj: GuiObject?, from: number?, delay: number?)
	if not (obj and obj:IsA("GuiObject")) then return end

	local uiScale, base = Motion.ScaleOf(obj)
	local token = (stampTokens[obj] or 0) + 1
	stampTokens[obj] = token

	if Motion.IsReduced() then
		uiScale.Scale = base
		return
	end

	uiScale.Scale = base * (from or STAMP_FROM)
	task.delay(delay or 0, function()
		if stampTokens[obj] ~= token or not obj.Parent then return end
		TweenService:Create(uiScale, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = base }):Play()
	end)
end

local function breathe(obj: GuiObject, uiScale: UIScale, token: number, target: number)
	local function step(to: number, andThen: () -> ())
		local tween = TweenService:Create(uiScale,
			TweenInfo.new(HOLD_BREATHE_TIME, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
			{ Scale = to })
		tween:Play()
		tween.Completed:Once(function()
			if holdTokens[obj] ~= token or not obj.Parent then return end
			andThen()
		end)
	end
	step(target * HOLD_BREATHE, function()
		step(target, function()
			breathe(obj, uiScale, token, target)
		end)
	end)
end

function Emphasis.Hold(obj: GuiObject?, held: boolean, scale: number?)
	if not (obj and obj:IsA("GuiObject")) then return end

	local uiScale, base = Motion.ScaleOf(obj)
	local token = (holdTokens[obj] or 0) + 1
	holdTokens[obj] = token
	local target = base * (scale or HOLD_SCALE)

	if Motion.IsReduced() then
		uiScale.Scale = if held then target else base
		return
	end

	if not held then
		TweenService:Create(uiScale, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Scale = base }):Play()
		return
	end

	local pop = TweenService:Create(uiScale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = target })
	pop:Play()
	pop.Completed:Once(function()
		if holdTokens[obj] ~= token or not obj.Parent then return end
		breathe(obj, uiScale, token, target)
	end)
end

return Emphasis
