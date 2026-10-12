--!strict
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer

-- Authored outlines use UIStroke ScaledSize and scale-positioned shadows, so they shrink with the UI by themselves.
-- 9-slice borders have no such mode: their corners stay the same pixel size while the card around them shrinks, so on
-- a phone they look several times too thick. SliceScale follows the screen height against the authored height, never up.
local REFERENCE_HEIGHT = 900
local MIN_SCALE = 0.4
local MIN_SLICE = 0.01
local BASE = "SliceBase"
local SET = "SliceSet"
local MATCH = 1e-3

local OutlineScaleController = {}

local scale = 1

local function isSliced(instance: Instance): boolean
	return (instance:IsA("ImageLabel") or instance:IsA("ImageButton")) and instance.ScaleType == Enum.ScaleType.Slice
end

-- Only values this controller set are rescaled: a slice that code has fitted since is left to that code. Clones carry
-- the attributes, so a copied card keeps its authored base.
local function fit(instance: Instance)
	if not isSliced(instance) then
		return
	end
	local image = instance :: ImageLabel
	local base, set = instance:GetAttribute(BASE), instance:GetAttribute(SET)
	if type(base) ~= "number" then
		base = image.SliceScale
		instance:SetAttribute(BASE, base)
	elseif type(set) ~= "number" or math.abs(image.SliceScale - set) > MATCH then
		return
	end
	local authored = base :: number
	image.SliceScale = if authored <= MIN_SLICE then authored else math.max(MIN_SLICE, authored * scale)
	instance:SetAttribute(SET, image.SliceScale)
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
