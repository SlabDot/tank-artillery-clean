--!strict
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Motion = require(script.Parent:WaitForChild("Motion"))

local STAGGER_STEP = 0.035
local STAGGER_TIME = 0.26
local STAGGER_SCALE = 0.92
local STAGGER_MAX = 14
local STAGGER_LEAD = 0.06
local TOUCH_STAGGER_STEP = 0.025
local TOUCH_STAGGER_MAX = 8

local STAGGER_EASE = TweenInfo.new(STAGGER_TIME, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

-- Phones are the CPU-bound case and a cascade is one tween per card: halve the budget
-- and tighten the step so the cascade still finishes in about the same time.
local IS_TOUCH = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

export type StaggerOptions = {
	step: number?,
	delay: number?,
	max: number?,
	from: number?,
}

local Stagger = {}

local staggerTokens: { [Instance]: number } = {}

-- LayoutOrder first, then reading order: plenty of hand-placed panels leave LayoutOrder at 0.
local function cascadeOrder(a: GuiObject, b: GuiObject): boolean
	if a.LayoutOrder ~= b.LayoutOrder then
		return a.LayoutOrder < b.LayoutOrder
	end
	local pa, pb = a.AbsolutePosition, b.AbsolutePosition
	if math.abs(pa.Y - pb.Y) > 4 then
		return pa.Y < pb.Y
	end
	return pa.X < pb.X
end

-- Scale, not position: a UIListLayout/UIGridLayout overwrites Position every frame, so a
-- positional cascade would animate nothing in a laid-out list.
function Stagger.Run(container: Instance?, opts: StaggerOptions?)
	if not (container and container:IsA("Instance")) then return end

	local token = (staggerTokens[container] or 0) + 1
	staggerTokens[container] = token

	local items: { GuiObject } = {}
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("GuiObject") and child.Visible then
			table.insert(items, child)
		end
	end
	if #items == 0 then return end
	table.sort(items, cascadeOrder)

	local o: StaggerOptions = opts or {}
	local step = o.step or (IS_TOUCH and TOUCH_STAGGER_STEP or STAGGER_STEP)
	local lead = o.delay or STAGGER_LEAD
	local budget = o.max or (IS_TOUCH and TOUCH_STAGGER_MAX or STAGGER_MAX)
	local from = o.from or STAGGER_SCALE

	if Motion.IsReduced() then
		for _, item in ipairs(items) do
			local uiScale, base = Motion.ScaleOf(item)
			uiScale.Scale = base
		end
		return
	end

	for index, item in ipairs(items) do
		local uiScale, base = Motion.ScaleOf(item)
		if index > budget then
			uiScale.Scale = base
		else
			uiScale.Scale = base * from
			task.delay(lead + (index - 1) * step, function()
				if staggerTokens[container] ~= token then return end
				if not item.Parent then return end
				TweenService:Create(uiScale, STAGGER_EASE, { Scale = base }):Play()
			end)
		end
	end
end

function Stagger.Settle(container: Instance?)
	if not container then return end
	staggerTokens[container] = (staggerTokens[container] or 0) + 1
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("GuiObject") then
			local uiScale, base = Motion.ScaleOf(child)
			uiScale.Scale = base
		end
	end
end

-- Panels flagged `UIAnimNoStagger` (Store, Starter Pack) ship their own entrance on the
-- same per-card UIScale; running both would double the animation.
function Stagger.TargetOf(frame: GuiObject): Instance?
	if frame:GetAttribute("UIAnimNoStagger") == true then return nil end
	local content = frame:FindFirstChild("Content") or frame:FindFirstChild("HOLDER")
	if not content then
		for _, child in ipairs(frame:GetChildren()) do
			if child:IsA("ScrollingFrame") and child.Visible then
				return child
			end
		end
		return nil
	end
	for _, child in ipairs(content:GetChildren()) do
		if child:IsA("ScrollingFrame") and child.Visible then
			return child
		end
	end
	return content
end

return Stagger
