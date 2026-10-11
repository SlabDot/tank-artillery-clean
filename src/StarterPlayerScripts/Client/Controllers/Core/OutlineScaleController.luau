--!strict
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer

-- UIStroke thickness and 9-slice borders are in pixels while the scaled UI around them shrinks with the screen, so on
-- a phone the outlines look several times too thick. They are scaled by the screen height against the height the UI
-- was authored at, never up.
local REFERENCE_HEIGHT = 800
local MIN_SCALE = 0.45
local MIN_THICKNESS = 1
local MIN_SLICE = 0.01
local BASE = "OutlineBase"
local SET = "OutlineSet"
local MATCH = 1e-3

local OutlineScaleController = {}

local scale = 1

local function propertyOf(instance: Instance): string?
	if instance:IsA("UIStroke") then
		return "Thickness"
	elseif (instance:IsA("ImageLabel") or instance:IsA("ImageButton")) and instance.ScaleType == Enum.ScaleType.Slice then
		return "SliceScale"
	end
	return nil
end

local function scaled(property: string, base: number): number
	local floor = if property == "Thickness" then MIN_THICKNESS else MIN_SLICE
	if base <= floor then
		return base
	end
	return math.max(floor, base * scale)
end

-- Only values this controller set are rescaled: anything code has written since (hover rings, size-fitted slices)
-- is left to that code.
local function fit(instance: Instance)
	local property = propertyOf(instance)
	if not property then
		return
	end
	local target = instance :: any
	local current = target[property] :: number
	local base, set = instance:GetAttribute(BASE), instance:GetAttribute(SET)
	if type(base) ~= "number" then
		base = current
		instance:SetAttribute(BASE, base)
	elseif type(set) ~= "number" or math.abs(current - set) > MATCH then
		return
	end
	local value = scaled(property, base :: number)
	target[property] = value
	instance:SetAttribute(SET, target[property])
end

local function measure(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 1
	end
	return math.clamp(camera.ViewportSize.Y / REFERENCE_HEIGHT, MIN_SCALE, 1)
end

function OutlineScaleController:Init() end

function OutlineScaleController:Start()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	local function refit()
		local nextScale = measure()
		if math.abs(nextScale - scale) < MATCH then
			return
		end
		scale = nextScale
		for _, instance in playerGui:GetDescendants() do
			fit(instance)
		end
	end
	local viewportChanged: RBXScriptConnection?
	local function watchCamera()
		if viewportChanged then
			viewportChanged:Disconnect()
		end
		local camera = Workspace.CurrentCamera
		if camera then
			viewportChanged = camera:GetPropertyChangedSignal("ViewportSize"):Connect(refit)
		end
		refit()
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)
	playerGui.DescendantAdded:Connect(fit)
	scale = measure()
	for _, instance in playerGui:GetDescendants() do
		fit(instance)
	end
	watchCamera()
end

return OutlineScaleController
