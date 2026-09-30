--!strict
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")

local BLUR_SIZE = 28
local DIM_ALPHA = 0.45

-- Sine both ways: the blur ramp is tracked continuously by the eye, and any ease with a
-- hard end shows up in it as a visible "click" at the finish.
local BACKDROP_IN = TweenInfo.new(0.26, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
local BACKDROP_OUT = TweenInfo.new(0.22, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)

local Backdrop = {}

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

-- Never WaitForChild here: this runs at require time and a miss would hang the whole
-- ModuleLoader Ignite.
local blur: BlurEffect
do
	local found = Lighting:FindFirstChild("BlurCustom")
	if found and found:IsA("BlurEffect") then
		blur = found
	else
		local made = Instance.new("BlurEffect")
		made.Name = "BlurCustom"
		made.Size = 0
		made.Parent = Lighting
		blur = made
	end
end

local dimGui: ScreenGui? = nil
local dimFrame: Frame? = nil

local backdropToken = 0
local backdropOn = false
local backdropOrder: number? = nil
local backdropSuspended = false

local function ensureDim(): Frame
	local existingGui, existingFrame = dimGui, dimFrame
	if existingGui and existingGui.Parent and existingFrame and existingFrame.Parent then
		return existingFrame
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "UIAnimDim"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = -1
	gui.Enabled = false

	local frame = Instance.new("Frame")
	frame.Name = "Dim"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.new(0, 0, 0)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ZIndex = 0
	-- An Active frame swallows input, which would break every flow that expects a click
	-- to land on the HUD while a panel is open (the tutorial spotlight above all).
	frame.Active = false
	frame.Parent = gui

	gui.Parent = playerGui
	dimGui, dimFrame = gui, frame
	return frame
end

function Backdrop.IsOn(): boolean
	return backdropOn
end

-- `order` is the DisplayOrder of the panel's ScreenGui; the dim sits one below it,
-- because panel orders are authored per ScreenGui and a fixed order would cover one.
function Backdrop.Set(on: boolean, order: number?)
	backdropToken += 1
	local myToken = backdropToken
	backdropOn = on
	if order then
		backdropOrder = order
	end

	local frame = ensureDim()
	local gui = dimGui :: ScreenGui

	if backdropSuspended then
		return
	end

	if on then
		if order then
			gui.DisplayOrder = order - 1
		end
		gui.Enabled = true
		TweenService:Create(frame, BACKDROP_IN, { BackgroundTransparency = DIM_ALPHA }):Play()
		TweenService:Create(blur, BACKDROP_IN, { Size = BLUR_SIZE }):Play()
	else
		TweenService:Create(frame, BACKDROP_OUT, { BackgroundTransparency = 1 }):Play()
		local out = TweenService:Create(blur, BACKDROP_OUT, { Size = 0 })
		out:Play()
		out.Completed:Once(function()
			if backdropToken ~= myToken then return end
			gui.Enabled = false
		end)
	end
end

-- UiCurtain hides every ScreenGui for cutscenes but can't reason about a Lighting blur
-- or this module's dim, so it asks here. The restore re-derives from `anyOpen` because
-- the panel may have closed during the cutscene.
function Backdrop.Suspend(anyOpen: () -> boolean): () -> ()
	if backdropSuspended then
		return function() end
	end
	backdropSuspended = true

	local frame = ensureDim()
	local gui = dimGui :: ScreenGui
	backdropToken += 1
	blur.Size = 0
	frame.BackgroundTransparency = 1
	gui.Enabled = false

	local done = false
	return function()
		if done then return end
		done = true
		backdropSuspended = false
		Backdrop.Set(anyOpen(), backdropOrder)
	end
end

return Backdrop
