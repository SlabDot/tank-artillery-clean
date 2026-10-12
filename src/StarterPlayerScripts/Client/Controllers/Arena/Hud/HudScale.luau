--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local UiTheme = require(ReplicatedStorage.Shared.Util.Ui.UiTheme)
local HudStyle = require(script.Parent:WaitForChild("HudStyle"))

local View = HudStyle.View
local EDGE = HudStyle.Edge

local HudScale = {}

local scaled: { UIScale } = {}

local function viewScale(): number
	local camera = Workspace.CurrentCamera
	local view = if camera then camera.ViewportSize else Vector2.new(View.ReferenceWidth, View.ReferenceHeight)
	local base = math.clamp(
		math.min(view.X / View.ReferenceWidth, view.Y / View.ReferenceHeight),
		View.MinScale,
		View.MaxScale
	)
	if UserInputService.TouchEnabled then
		base = math.max(base, View.TouchMinScale)
	end
	return math.min(base, (view.X - EDGE * 2) / HudStyle.Overlay.WidestPanel)
end

local function applyScales()
	local value = viewScale()
	for _, scale in scaled do
		scale.Scale = value
	end
end

function HudScale.Holder(parent: Instance, name: string, size: Vector2, position: UDim2, anchor: Vector2): Frame
	local frame = UiTheme.Frame(parent, UDim2.fromOffset(size.X, size.Y), position, nil, name)
	frame.AnchorPoint = anchor
	frame.BackgroundTransparency = 1
	table.insert(scaled, UiTheme.New("UIScale", { Name = "ViewScale" }, frame))
	return frame
end

function HudScale.Watch(janitor: any)
	local function watchCamera()
		local camera = Workspace.CurrentCamera
		if camera then
			janitor:Add(camera:GetPropertyChangedSignal("ViewportSize"):Connect(applyScales), "Disconnect", "Viewport")
		end
		applyScales()
	end
	janitor:Add(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera), "Disconnect")
	watchCamera()
end

return HudScale
