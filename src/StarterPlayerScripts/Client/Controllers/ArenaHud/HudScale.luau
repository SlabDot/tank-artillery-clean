--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)

local View = HudStyle.View
local EDGE = HudStyle.Edge

local HudScale = {}

local scaled: { [UIScale]: HudTypes.ScaleKind } = {}

local function viewScales(): (number, number, number)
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
	local top = math.min(base, (view.X - EDGE) / HudStyle.Top.RowWidth)
	local dockWidth = (view.X - EDGE * 2) / HudStyle.Dock.Width
	local dock = math.min(base, dockWidth, view.Y * View.DockMaxHeight / HudStyle.Dock.TotalHeight)
	return math.min(base, (view.X - EDGE * 2) / HudStyle.Top.CalloutSize.X), top, dock
end

local function applyScales()
	local base, top, dock = viewScales()
	for scale, kind in scaled do
		scale.Scale = if kind == "dock" then dock elseif kind == "top" then top else base
	end
end

function HudScale.Holder(
	parent: Instance,
	name: string,
	size: Vector2,
	position: UDim2,
	anchor: Vector2,
	kind: HudTypes.ScaleKind
): Frame
	local frame = UiTheme.Frame(parent, UDim2.fromOffset(size.X, size.Y), position, nil, name)
	frame.AnchorPoint = anchor
	frame.BackgroundTransparency = 1
	local scale = UiTheme.New("UIScale", { Name = "ViewScale" }, frame)
	scaled[scale] = kind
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
